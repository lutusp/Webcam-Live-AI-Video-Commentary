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

# this program requres that an image-capable server (llama-server or ollama)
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
    # print(f"Mime type: {mime_type}")
    with open(file_path, "rb") as image_file:
        encoded_string = base64.b64encode(image_file.read()).decode("utf-8")
    return f"data:{mime_type};base64,{encoded_string}"


# dual-purpose: a text prompt, with or without an image


def get_AI_reply(server_url, model_id, system_prompt, query, image_uri=False):
    # if an image URI is present
    if image_uri:
        response = requests.post(
            f"{server_url}/chat/completions",
            json={
                "model": model_id,
                "keep_alive": -1,  # Keeps the model loaded indefinitely
                "messages": [
                    {"role": "system", "content": system_prompt},
                    {
                        "role": "user",
                        "content": [
                            {"type": "image_url", "image_url": {"url": image_uri}},
                            {"type": "text", "text": query},
                        ],
                    },
                ],
                "max_tokens": 256,
                "cache_prompt": True,
            },
            proxies={"http": None, "https": None},
        )

    # else a plain text prompt
    else:
        response = requests.post(
            f"{server_url}/chat/completions",
            json={
                "model": model_id,
                "keep_alive": -1,  # Keeps the model loaded indefinitely
                "messages": [
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": query},
                ],
                "max_tokens": 256,
                "cache_prompt": True,
            },
            proxies={"http": None, "https": None},
        )
    return response.json()["choices"][0]["message"]["content"]


def process_image(server_url, model_id, system_prompt, query, full_path):
    image_uri = image_to_data_uri(full_path)

    # let the AI model describe the image
    reply = get_AI_reply(
        server_url,
        model_id,
        system_prompt,
        query,
        image_uri,
    )

    # show AI reply in the terminal
    print(reply)
    sys.stdout.flush()

    # now for voice synthesis
    # NOTE: must acquire at least one Piper voice ... like this:
    # $ cd piper_voices
    # $ mkdir amy
    # $ cd amy
    # $ python3 -m piper.download_voices en_US-amy-medium
    # feel free to add other voices from the Piper website:
    # https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US

    piper_voice = "amy"
    voice_file_path = glob.glob(f"piper_voices/{piper_voice}/*.onnx")[0]
    subprocess.run(["piper", "-m", voice_file_path], input=reply, text=True)


def main():
    host = "localhost"
    found = False
    # test for live ports : ollama (11434) and llama-server (9931)
    for port in [11434, 9931]:
        if test_port_open(host, port):
            found = True
            break
    if not found:
        print("Running server not found, quitting.")
        quit()
    else:
        print(f"Located running server on port {port}.")
    server_url = f"http://{host}:{port}/v1"
    print(f"server url: {server_url}")
    # use the smallest practical model
    model_id = "ggml-org--gemma-4-E2B-it-GGUF"

    system_prompt = "You are a helpful assistant."
    query = "create a humorous description of this picture, in 10 or fewer words, and no emojis."

    # choose: camera_capture (True) or test images (False)
    camera_capture = True

    tempimage = "webcam_frame.jpg"
    if camera_capture:
        cap = cv2.VideoCapture(0)
        cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
        # repeat until user kills program
        while True:
            # important: to stay synchronized, flush unused frames
            for _ in range(5):
                ret, frame = cap.read()
            if ret:
                # Save the captured frame to a file
                cv2.imwrite(tempimage, frame)
                # print("Frame saved successfully!")
                process_image(server_url, model_id, system_prompt, query, tempimage)
            else:
                print("Error: Failed to grab frame.")

    else:  # use test images
        dir = Path("test_images")
        files = [f for f in dir.iterdir() if f.is_file()]
        for fn in files:
            full_path = str(fn.resolve())
            print(f"\nImage: {fn}")
            process_image(server_url, model_id, system_prompt, query, full_path)


if __name__ == "__main__":
    main()
