# Mobile Model Loading Extensions

This document describes the mobile model loading extensions for NobodyWho that enable asynchronous model loading with progress tracking on mobile platforms.

## Overview

Mobile platforms require models to be dumped from `res://` to `user://` directory for proper access. These extensions provide:

- **Asynchronous Loading**: Non-blocking model loading with progress updates
- **Model Caching**: Automatic detection of whether models need re-dumping based on file metadata
- **Progress Tracking**: Real-time progress updates (0-100%) during model file copying
- **Modular Design**: Separate files that don't modify existing code

## New Components

### 1. `NobodyWhoMobileLoader` Node

A standalone node for loading models asynchronously.

```gdscript
# Add to your scene
var mobile_loader = NobodyWhoMobileLoader.new()
add_child(mobile_loader)

# Connect signals
mobile_loader.progress_changed.connect(_on_progress)
mobile_loader.loading_completed.connect(_on_completed)

# Start loading
mobile_loader.load_model_async("res://model.gguf", "user://dumped_model.gguf")
```

### 2. `NobodyWhoModelExtension` Node

An extension that can be added as a child of existing `NobodyWhoModel` nodes to add mobile loading capabilities.

```gdscript
# Add as child of NobodyWhoModel
var extension = NobodyWhoModelExtension.new()
model_node.add_child(extension)

# Load the parent model asynchronously
extension.load_parent_model_async()
```

### 3. Metadata System

Automatic tracking of model versions to avoid unnecessary re-dumping:

- Stores file size, modification time, and filename
- Compares source and destination models
- Only dumps when needed (new/modified models)

## Usage Examples

### Basic Mobile Loading

```gdscript
extends Node

@onready var mobile_loader = $MobileLoader
@onready var chat_model = $ChatModel
@onready var progress_bar = $ProgressBar

const MODEL_SOURCE = "res://Llama-3.2-3B-Instruct-Q4_K_M.gguf"
const MODEL_DEST = "user://dumped_chat.gguf"

func _ready():
    mobile_loader.progress_changed.connect(_on_progress)
    mobile_loader.loading_completed.connect(_on_completed)

    # Start loading
    mobile_loader.load_model_async(MODEL_SOURCE, MODEL_DEST)

func _on_progress(progress: float):
    progress_bar.value = progress
    print("Loading: %.1f%%" % progress)

func _on_completed():
    # Update model to use dumped version
    chat_model.model_path = MODEL_DEST
    print("Model ready!")
```

### Using Model Extension

```gdscript
extends Node

@onready var model_extension = $ChatModel/ModelExtension
@onready var loading_screen = $LoadingScreen

func _ready():
    model_extension.progress_changed.connect(_on_progress)
    model_extension.model_ready.connect(_on_model_ready)

    # This will automatically dump the parent model if needed
    model_extension.load_parent_model_async()

func _on_progress(progress: float):
    loading_screen.show_progress(progress)

func _on_model_ready():
    loading_screen.hide()
    # Model is now ready to use
```

## File Structure

```
nobodywho/godot/src/
├── metadata.rs              # Model metadata tracking
├── mobile_loading.rs        # NobodyWhoMobileLoader node
└── model_extensions.rs      # NobodyWhoModelExtension node

demo-game/
├── mobile_chat_demo.gd      # Demo script using mobile loading
├── mobile_world_demo.tscn   # Demo scene with mobile loading
└── chat.gd                  # Original script (unchanged)
```

## Signals

### NobodyWhoMobileLoader & NobodyWhoModelExtension

- `progress_changed(progress: float)` - Emitted during loading (0-100)
- `loading_completed()` - Emitted when loading finishes
- `model_ready()` - Emitted when model is ready to use (ModelExtension only)

## Best Practices

1. **Load Early**: Start model loading as early as possible in your game startup
2. **Show Progress**: Always connect to `progress_changed` to show loading progress
3. **Cache Awareness**: The system automatically handles caching - subsequent loads of unchanged models are instant
4. **Error Handling**: Monitor console output for any loading errors
5. **File Export**: Ensure model files are included in your export settings

## Migration Guide

To add mobile loading to existing projects:

1. **Keep Original Code**: Don't modify existing scripts
2. **Add New Nodes**: Use `NobodyWhoMobileLoader` or `NobodyWhoModelExtension`
3. **Update Model Paths**: Set model paths to `user://` versions after loading
4. **Connect Signals**: Handle progress and completion events

## Performance Notes

- **First Load**: Models are copied from `res://` to `user://` (slower)
- **Subsequent Loads**: Cached models load instantly if unchanged
- **Memory Usage**: Only one copy of the model exists in memory
- **Thread Safety**: Loading happens on background threads

## Troubleshooting

### Model Not Loading

- Check that source file exists in `res://`
- Verify model files are included in export settings
- Check console for error messages

### Progress Stuck

- Large models may take time - progress updates every 100ms
- If stuck for >5 seconds, loading will timeout and complete

### Path Issues

- Always use `res://` for source paths
- Always use `user://` for destination paths
- Use forward slashes in paths

## Example Scene Setup

```
MobileWorld (Control)
├── ChatModel (NobodyWhoModel)
├── MobileLoader (NobodyWhoMobileLoader)
├── NobodyWhoChat (NobodyWhoChat)
│   └── model_node -> ../ChatModel
└── UI Elements (Progress bar, etc.)
```

This modular approach ensures you can add mobile loading capabilities without modifying existing code, reducing merge conflicts and maintaining compatibility.

