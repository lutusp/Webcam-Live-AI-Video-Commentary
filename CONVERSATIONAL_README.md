# Webcam Live AI Video Commentary - Conversational Version

<div align="center"><h2> (coded and summarized by DSH)</h2></div>

## Overview

This is a **separate program** from the original `webcam_processor.py`. It creates a **continuous conversation** with an LLM over a live video feed, rather than processing each frame independently.

## Key Differences from Original

### Original (`webcam_processor.py`)
- **Stateless**: Each frame is processed independently
- **No memory**: LLM has no context from previous frames
- **Fast**: Small requests, quick responses
- **Simple**: One image + one query per request

### Conversational (`webcam_processor_conversational.py`)
- **Stateful**: Maintains conversation history across frames
- **Contextual**: LLM can reference previous images and comments
- **Slower**: Larger requests as context grows
- **Richer**: Enables continuous dialogue and comparison over time

## Features

### 1. Continuous Conversation
- LLM sees the full conversation history (within context limits)
- Can reference previous images: "Comparing this frame to the last one..."
- Builds on previous comments and observations

### 2. Configurable Context Window
- Set `max_context_tokens` based on your model's capacity:
  - **Small models (4K context)**: Use 3000-4000 tokens
  - **Medium models (8K context)**: Use 6000-7000 tokens
  - **Large models (32K+ context)**: Use 20000+ tokens

### 3. Automatic Context Management
When approaching the token limit, the program:

**Option A: Summarization** (preferred when available)
- Asks the LLM to summarize older conversation history
- Replaces old messages with a concise summary
- Preserves key observations while saving tokens

**Option B: Rolling Window** (fallback)
- Removes oldest exchanges (user + assistant pairs)
- Keeps recent context intact
- Simple and reliable

The program automatically chooses the best strategy based on available history.

### 4. Pause/Resume Controls
- Press **'p'** to pause the conversation
- Press **'r'** to resume
- Press **'q'** to quit

*Note: Keyboard controls require the OpenCV window to have focus, or you can modify the code to use a separate input thread.*

## Installation

Uses the same installation process as the original program, but with separate installer scripts:

**Linux:**
```bash
bash install_run_conversational.sh
```

**Windows 11:**
```powershell
powershell -ExecutionPolicy Bypass -File .\install_run_conversational_win.ps1
```

Both installers will:
1. Create/activate the Python virtual environment
2. Install dependencies from `requirements.txt`
3. Download the Piper voice (if needed)
4. Launch `webcam_processor_conversational.py`

## Configuration

Edit these variables at the top of `main()` in `webcam_processor_conversational.py`:

```python
# Model selection (use smallest practical model for speed)
model_id = "ggml-org--gemma-4-E2B-it-GGUF"

# System prompt for the conversation
system_prompt = "You are a helpful assistant engaged in a continuous conversation about a live video feed. You can reference previous images and comments. Keep responses concise (1-2 sentences) unless asked for more detail."

# Query template (can reference previous context)
query = "describe what you see in this frame, building on our ongoing conversation."

# Context window size (adjust based on your model)
max_context_tokens = 8000
```

## Performance Considerations

### Token Usage
- **Text**: ~4 characters per token (rough estimate)
- **Images**: ~1000-2000 tokens per image (depending on resolution)
- **System prompt**: ~50-100 tokens
- **Each exchange**: ~1100-2100 tokens (image + text + response)

### Context Window Strategy
With an 8K token limit:
- You can fit ~3-4 complete exchanges (image + text + response)
- Older exchanges will be summarized or rolled off
- The LLM retains a summary of earlier context

### Response Time
- **First few frames**: Fast (small context)
- **Later frames**: Slower (growing context)
- **After summarization**: Faster (compacted context)

## Use Cases

### Good For:
- **Continuous monitoring**: "Has anything changed since the last frame?"
- **Activity tracking**: "Compare this frame to previous ones"
- **Narrative building**: "Tell a story about what's happening over time"
- **Contextual analysis**: "Based on what we've seen, what's likely to happen next?"

### Not Ideal For:
- **Quick snapshots**: Use the original stateless version
- **Very long sessions**: Context will be summarized/trimmed
- **Resource-constrained systems**: Larger requests take more compute

## Example Interaction

```
Frame 1:
User: [Image #1] describe what you see in this frame
AI: I see a person sitting at a desk with a laptop.

Frame 2:
User: [Image #2] describe what you see in this frame
AI: The same person is still at the desk, but now they're typing on the laptop.

Frame 3:
User: [Image #3] describe what you see in this frame
AI: Comparing this to the previous frames, the person has stood up and is stretching. They've been sitting for a while based on our conversation.

Frame 4 (after context management):
User: [Previous context summary: We've been monitoring a person at a desk. They were sitting, then typing, then standing and stretching.]
User: [Image #4] describe what you see in this frame
AI: The person is now walking toward the kitchen area, continuing their movement from the stretching position.
```

## Technical Details

### Message History Structure
```python
history = [
    {"role": "user", "content": [
        {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64,..."}},
        {"type": "text", "text": "[Image #1] describe what you see"}
    ]},
    {"role": "assistant", "content": "I see a person at a desk..."},
    # ... more exchanges
]
```

### Context Management Flow
1. Check estimated token usage after each exchange
2. If approaching limit (within 500 tokens):
   - Try summarization if ≥6 messages in history
   - Otherwise, roll off oldest exchange
3. Recalculate token estimate
4. Continue processing

### Token Estimation
- Conservative estimates to avoid exceeding limits
- Actual tokenization varies by model
- Adjust `max_context_tokens` if you see truncation errors

## Troubleshooting

### "Context length exceeded" errors
- Reduce `max_context_tokens`
- Use a smaller model
- Increase summarization frequency

### Slow responses
- Reduce `max_context_tokens`
- Use a smaller/faster model
- Check that `keep_alive: -1` is working (model stays loaded)

### LLM forgets context too quickly
- Increase `max_context_tokens` (if your model supports it)
- Use a model with better long-context handling
- Adjust summarization to preserve more detail

### Virtual environment issues
- Make sure you're using the installer scripts (`install_run_conversational.sh` or `install_run_conversational_win.ps1`)
- These scripts automatically set up the virtual environment and install dependencies
- Don't run `python3 webcam_processor_conversational.py` directly without activating the venv first

## Comparison with Original

| Feature | Original | Conversational |
|---------|----------|----------------|
| Memory | None | Full history (within limits) |
| Context | Single frame | Multiple frames + text |
| Speed | Fast | Slower (growing context) |
| Complexity | Simple | Moderate |
| Use case | Snapshots | Continuous dialogue |
| Token usage | Low | High (managed) |
| Installer | `install_run.sh` | `install_run_conversational.sh` |

## Future Enhancements

Potential improvements:
- **Keyboard controls**: Add proper non-blocking input handling
- **Conversation export**: Save history to file for review
- **Image compression**: Reduce token usage for images
- **Semantic summarization**: Use embeddings to preserve important context
- **Multi-modal queries**: Ask questions about specific past frames
- **Conversation branches**: Fork conversation for different scenarios

## License

Same as the original project (see LICENSE file).
