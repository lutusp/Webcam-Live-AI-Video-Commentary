#!/usr/bin/python3

import base64
import mimetypes
import sys
import requests
from pathlib import Path
import subprocess
import glob
import cv2
import socket
import time
#import json
#from collections import deque

# this program creates a continuous conversation with an LLM over a live video feed
# unlike the stateless version, this maintains context across multiple frames and queries
#
# this program requires that an image-capable server (llama-server or ollama)
# be running at the specified URL and have the specified model available
#
# always use the smallest practical model to speed up response time


def test_port_open(host: str, port: int, timeout: float = 1.0) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.settimeout(timeout)
        # connect_ex returns 0 if the connection succeeds (port is open)
        return s.connect_ex((host, port)) == 0


# this is required to convert images into
# a data form readable by an LLM


def image_to_data_uri(file_path):
    mime_type, _ = mimetypes.guess_type(file_path)
    if mime_type is None:
        mime_type = "image/png"  # Default fallback
    with open(file_path, "rb") as image_file:
        encoded_string = base64.b64encode(image_file.read()).decode("utf-8")
    return f"data:{mime_type};base64,{encoded_string}"


class ConversationalProcessor:
    def __init__(self, server_url, model_id, system_prompt, max_context_tokens=8000):
        self.server_url = server_url
        self.model_id = model_id
        self.system_prompt = system_prompt
        self.max_context_tokens = max_context_tokens
        
        # conversation history: list of message dicts
        # each message is {"role": "user"/"assistant", "content": [...]}
        self.history = []
        
        # track approximate token usage
        self.estimated_tokens = 0
        
        # pause state
        self.paused = False
        
        # image counter for labeling
        self.image_counter = 0
    
    def estimate_tokens(self, text):
        # rough estimate: ~4 characters per token for English text
        # this is conservative; actual tokenization varies by model
        return len(text) // 4
    
    def estimate_image_tokens(self):
        # rough estimate: images typically cost 1000-2000 tokens depending on resolution
        # using a conservative estimate
        return 1500
    
    def add_user_message(self, query, image_uri=None):
        # build message content
        content = []
        
        if image_uri:
            self.image_counter += 1
            content.append({
                "type": "image_url",
                "image_url": {"url": image_uri}
            })
            self.estimated_tokens += self.estimate_image_tokens()
        
        # add text with image label if present
        if image_uri:
            text = f"[Image #{self.image_counter}] {query}"
        else:
            text = query
        
        content.append({"type": "text", "text": text})
        self.estimated_tokens += self.estimate_tokens(text)
        
        message = {"role": "user", "content": content}
        self.history.append(message)
        
        # check if we need to trim context
        self._manage_context()
    
    def add_assistant_message(self, reply):
        message = {"role": "assistant", "content": reply}
        self.history.append(message)
        self.estimated_tokens += self.estimate_tokens(reply)
    
    def _manage_context(self):
        # if we're getting close to the limit, start trimming
        # leave a buffer of 500 tokens for the next response
        buffer = 500
        
        if self.estimated_tokens < (self.max_context_tokens - buffer):
            return
        
        print(f"\n[Context management: {self.estimated_tokens} tokens, limit {self.max_context_tokens}]")
        
        # strategy: try summarization first if we have enough history
        if len(self.history) >= 6:  # need at least 3 exchanges to summarize
            self._try_summarization()
        else:
            # fall back to rolling off old messages
            self._roll_off_oldest()
    
    def _try_summarization(self):
        # ask the LLM to summarize older context
        # keep the last 2 exchanges (4 messages) intact
        keep_recent = 4
        if len(self.history) <= keep_recent:
            self._roll_off_oldest()
            return
        
        older_messages = self.history[:-keep_recent]
        recent_messages = self.history[-keep_recent:]
        
        # build a summarization prompt
        summary_prompt = {
            "role": "user",
            "content": [
                {
                    "type": "text",
                    "text": "Summarize the following conversation history in 2-3 sentences, preserving key observations and context. Be concise but maintain important details:\n\n" +
                    self._format_messages_for_summary(older_messages)
                }
            ]
        }
        
        try:
            # make a separate request for summarization (no image)
            summary_reply = self._make_request([summary_prompt], max_tokens=150)
            
            # replace older messages with summary
            self.history = [
                {"role": "system", "content": self.system_prompt},
                {"role": "user", "content": [{"type": "text", "text": f"[Previous context summary: {summary_reply}]"}]},
                {"role": "assistant", "content": "Understood. I have the context from our previous conversation."},
            ] + recent_messages
            
            # recalculate token estimate
            self.estimated_tokens = self.estimate_tokens(summary_reply)
            for msg in recent_messages:
                if isinstance(msg["content"], str):
                    self.estimated_tokens += self.estimate_tokens(msg["content"])
                else:
                    for item in msg["content"]:
                        if item["type"] == "text":
                            self.estimated_tokens += self.estimate_tokens(item["text"])
                        elif item["type"] == "image_url":
                            self.estimated_tokens += self.estimate_image_tokens()
            
            print(f"[Summarized {len(older_messages)} messages, now at ~{self.estimated_tokens} tokens]")
            
        except Exception as e:
            print(f"[Summarization failed: {e}, falling back to rolling off messages]")
            self._roll_off_oldest()
    
    def _format_messages_for_summary(self, messages):
        # convert messages to readable text for summarization
        lines = []
        for msg in messages:
            role = msg["role"]
            content = msg["content"]
            
            if isinstance(content, str):
                lines.append(f"{role}: {content}")
            else:
                # extract text parts, skip images
                text_parts = [item["text"] for item in content if item["type"] == "text"]
                if text_parts:
                    lines.append(f"{role}: {' '.join(text_parts)}")
        
        return "\n".join(lines)
    
    def _roll_off_oldest(self):
        # remove oldest user/assistant pair (2 messages)
        # always keep at least the system prompt and 1 exchange
        if len(self.history) <= 3:  # system + 1 exchange
            return
        
        # remove first 2 messages (oldest exchange)
        removed = self.history[:2]
        self.history = self.history[2:]
        
        # recalculate tokens (rough)
        for msg in removed:
            content = msg["content"]
            if isinstance(content, str):
                self.estimated_tokens -= self.estimate_tokens(content)
            else:
                for item in content:
                    if item["type"] == "text":
                        self.estimated_tokens -= self.estimate_tokens(item["text"])
                    elif item["type"] == "image_url":
                        self.estimated_tokens -= self.estimate_image_tokens()
        
        print(f"[Rolled off oldest exchange, now at ~{self.estimated_tokens} tokens]")
    
    def _make_request(self, messages, max_tokens=256):
        # make a request to the LLM
        response = requests.post(
            f"{self.server_url}/chat/completions",
            json={
                "model": self.model_id,
                "keep_alive": -1,  # Keeps the model loaded indefinitely
                "messages": messages,
                "max_tokens": max_tokens,
                "cache_prompt": True,
            },
            proxies={"http": None, "https": None},
        )
        return response.json()["choices"][0]["message"]["content"]
    
    def get_ai_reply(self, query, image_uri=None):
        # add the user message to history
        self.add_user_message(query, image_uri)
        
        # build the full message list with system prompt
        messages = [{"role": "system", "content": self.system_prompt}] + self.history
        
        # get reply from LLM
        reply = self._make_request(messages)
        
        # add assistant message to history
        self.add_assistant_message(reply)
        
        return reply
    
    def pause(self):
        self.paused = True
        print("\n[CONVERSATION PAUSED - press 'r' to resume, 'q' to quit]")
    
    def resume(self):
        self.paused = False
        print("\n[CONVERSATION RESUMED]")
    
    def reset(self):
        # clear history but keep system prompt
        self.history = []
        self.estimated_tokens = 0
        self.image_counter = 0
        print("\n[CONVERSATION RESET]")


def process_frame(processor, server_url, model_id, system_prompt, query, full_path):
    image_uri = image_to_data_uri(full_path)
    
    # get AI reply from conversational processor
    reply = processor.get_ai_reply(query, image_uri)
    
    # show AI reply in the terminal
    print(reply)
    sys.stdout.flush()
    
    # now for voice synthesis
    # NOTE: the installer normally installs
    # one default Piper voice (amy)
    # feel free to add other voices from the Piper website:
    # https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US
    
    piper_voice = "amy"  # change to another installed voice
    voice_file_path = glob.glob(f"piper_voices/{piper_voice}/*.onnx")[0]
    subprocess.run(["piper", "-m", voice_file_path], input=reply, text=True)


def main():
    # user-configurable entries:
    # use the smallest practical model
    model_id = "ggml-org--gemma-4-E2B-it-GGUF"
    #model_id="Qwen4-35B-A3B-FP8" # testing

    system_prompt = """You are a helpful assistant engaged in a continuous conversation about a live video feed.
    You can reference previous images and comments. Keep responses short (2-3 sentences) unless asked for more detail."""
    query = "describe what you see in this frame, building on our ongoing conversation."
    
    # context window configuration
    # adjust based on your model's capacity:
    # - small models (4K): use 3000-4000
    # - medium models (8K): use 6000-7000
    # - large models (32K+): use 20000+
    max_context_tokens = 8000
    
    host = "localhost"
    found = False
    # test for live ports : ollama (11434) or llama-server (9931)
    for port in [11434, 9931]:
        if test_port_open(host, port):
            found = True
            break
    if not found:
        print("Error: Running AI server not found, quitting.")
        quit()
    else:
        print(f"Located running server on port {port}.")
    server_url = f"http://{host}:{port}/v1"
    
    # initialize conversational processor
    processor = ConversationalProcessor(
        server_url, 
        model_id, 
        system_prompt,
        max_context_tokens=max_context_tokens
    )
    
    print("\nConversational mode initialized.")
    print(f"Max context tokens: {max_context_tokens}")
    print("Controls: 'p' to pause, 'r' to resume, 'q' to quit\n")
    
    # choose: camera_capture (True) or test images (False)
    camera_capture = True
    
    tempimage = "webcam_frame.jpg"
    if camera_capture:
        cap = cv2.VideoCapture(0)
        cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        
        # repeat until user kills program
        while True:
            # check for keyboard input (non-blocking)
            # note: this requires cv2 window focus, or use a separate thread
            # for now, we'll just process frames continuously
            
            if processor.paused:
                time.sleep(0.5)  # wait while paused
                continue
            
            # important: to stay synchronized, flush unused frames
            for _ in range(5):
                ret, frame = cap.read()
            if ret:
                # Save the captured frame to a file
                cv2.imwrite(tempimage, frame)
                process_frame(processor, server_url, model_id, system_prompt, query, tempimage)
            else:
                print("Error: Failed to grab frame.")
    
    else:  # use test images
        dir = Path("test_images")
        files = [f for f in dir.iterdir() if f.is_file()]
        for fn in files:
            full_path = str(fn.resolve())
            print(f"\nImage: {fn}")
            process_frame(processor, server_url, model_id, system_prompt, query, full_path)


if __name__ == "__main__":
    main()