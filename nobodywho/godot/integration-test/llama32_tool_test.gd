extends NobodyWhoChat

## Test script to reproduce Llama 3.2 tool calling crash
## Run with: godot --headless llama32_tool_test.tscn

func _ready():
	print("=".repeat(60))
	print("LLAMA 3.2 TOOL CALLING TEST")
	print("=".repeat(60))
	
	# Set up model
	model_node = get_node("../Model")
	system_prompt = "You are a helpful assistant."
	
	# Enable debug logging
	set_log_level("DEBUG")
	
	print("\n[TEST] Adding tool...")
	add_tool(respond_tool, "Respond to the user with a message.")
	print("[TEST] ✅ Tool added successfully (no crash yet)")
	
	print("\n[TEST] Starting worker...")
	start_worker()
	print("[TEST] ✅ Worker started (no crash yet)")
	
	print("\n[TEST] Sending message that will trigger grammar initialization...")
	say("Hello!")
	
	var response = await response_finished
	print("\n[TEST] ✅ Got response: %s" % response)
	print("[TEST] ✅ Test passed!")
	
	get_tree().quit(0)

func respond_tool(message: String) -> String:
	# This is never executed - schema is auto-generated from signature
	return ""






