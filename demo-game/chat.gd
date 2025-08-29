extends NobodyWhoChat

var selected_potion = null
var chat_model_loaded = false

# Mobile model loading paths
const CHAT_MODEL_PATH = "res://Llama-3.2-3B-Instruct-Q4_K_M.gguf"
const CHAT_MODEL_DEST = "user://dumped_chat.gguf"

func _ready() -> void:
	# Start mobile model loading
	load_model_for_mobile()

func _on_response_updated(new_token: String) -> void:
	%SpeechBubbleLabel.text += new_token.replace("\n", "")

func _on_response_finished(response: String) -> void:
	# re-enable text input
	%TextEdit.editable = true
	%TextEdit.text = ""

func _on_send_button_pressed() -> void:
	await user_submitted_text()

func _on_text_edit_text_submitted(new_text: String) -> void:
	await user_submitted_text()

func user_submitted_text():
	# disable the input box
	%TextEdit.editable = false
	
	# fetch the text
	var text = %TextEdit.text
	
	# reset the speech bubble
	%SpeechBubbleLabel.text = ""
	
	# send user text to the llm
	say(%TextEdit.text)
	
	# test if they asked to buy a potion using simple text matching
	var potion = match_potion_request(%TextEdit.text)
	if potion != null:
		confirm_buy_potion(potion)

func match_potion_request(text: String):
	# Simple text matching for potion requests
	# Returns the name of the potion if a request is detected, null otherwise
	var lower_text = text.to_lower()
	
	# Health potion keywords
	if ("health" in lower_text and ("potion" in lower_text or "buy" in lower_text)) or \
	   ("red" in lower_text and ("potion" in lower_text or "buy" in lower_text)) or \
	   ("healing" in lower_text and ("potion" in lower_text or "buy" in lower_text)) or \
	   ("round" in lower_text and "bottle" in lower_text):
		return "health_potion"
	
	# Mana potion keywords
	if ("mana" in lower_text and ("potion" in lower_text or "buy" in lower_text)) or \
	   ("blue" in lower_text and ("potion" in lower_text or "buy" in lower_text)) or \
	   ("triangle" in lower_text and ("flask" in lower_text or "bottle" in lower_text)):
		return "mana_potion"
	
	# Strength potion keywords
	if ("strength" in lower_text and ("potion" in lower_text or "buy" in lower_text)) or \
	   ("orange" in lower_text and ("potion" in lower_text or "buy" in lower_text)) or \
	   ("test tube" in lower_text) or \
	   ("damage" in lower_text and ("potion" in lower_text or "buy" in lower_text)):
		return "strength_potion"
	
	return null

func confirm_buy_potion(potion: String):
	selected_potion = potion
	if potion == "health_potion":
		%ConfirmLabel.text = "Buy health potion for 3 gold?"
	elif potion == "mana_potion":
		%ConfirmLabel.text = "Buy mana potion for 3 gold?"
	elif potion == "strength_potion":
		%ConfirmLabel.text = "Buy strength potion for 3 gold?"
	else:
		assert(false) # unreachable, if we're ever here, it's a bug.
	%ConfirmBox.visible = true

func _on_yes_button_pressed() -> void:
	if selected_potion == "health_potion":
		%HealthPotionSprite.visible = false
	elif selected_potion == "mana_potion":
		%ManaPotionSprite.visible = false
	elif selected_potion == "strength_potion":
		%StrengthPotionSprite.visible = false
	
	%SpeechBubbleLabel.text = ""
	%ConfirmBox.visible = false

	say("*user has confirmed buying a " + selected_potion + "*")
	selected_potion = null

func _on_no_button_pressed() -> void:
	%ConfirmBox.visible = false
	selected_potion = null

func load_model_for_mobile():
	# Show loading screen
	$"../Loading".visible = true
	$"../Loading/VBox/Stage".text = "Checking model..."
	$"../Loading/VBox/Progress".value = 0
	$"../Loading/VBox/LoadModelButton".visible = false
	
	print("Checking if source model exists: ", CHAT_MODEL_PATH)
	
	# Check if the async loading function exists and source file exists
	if $"../ChatModel".has_method("load_model_asynchronously"):
		print("load_model_asynchronously method found")
		
		# Check if source file exists
		if FileAccess.file_exists(CHAT_MODEL_PATH):
			print("Source file exists, starting async loading")
			$"../Loading/VBox/Stage".text = "Loading chat model..."
			
			# Connect to model loading signals
			if not $"../ChatModel".progress_changed.is_connected(_on_chat_model_progress):
				$"../ChatModel".progress_changed.connect(_on_chat_model_progress)
			if not $"../ChatModel".loading_completed.is_connected(_on_chat_model_loaded):
				$"../ChatModel".loading_completed.connect(_on_chat_model_loaded)
			
			# Start loading chat model asynchronously
			$"../ChatModel".load_model_asynchronously(CHAT_MODEL_PATH, CHAT_MODEL_DEST)
		else:
			print("Source file not found: ", CHAT_MODEL_PATH)
			$"../Loading/VBox/Stage".text = "Model file not found, using original path"
			# Fallback to original model path
			$"../ChatModel".model_path = CHAT_MODEL_PATH
			initialize_chat_system()
	else:
		print("load_model_asynchronously method not found, using fallback")
		$"../Loading/VBox/Stage".text = "Using original model path"
		# Fallback to original model path
		$"../ChatModel".model_path = CHAT_MODEL_PATH
		initialize_chat_system()

func _on_chat_model_progress(progress: float):
	$"../Loading/VBox/Progress".value = progress
	$"../Loading/VBox/Stage".text = "Loading chat model: %.1f%%" % progress

func _on_chat_model_loaded():
	print("Chat model async loading completed!")
	chat_model_loaded = true
	
	# Check if the dumped file actually exists
	if FileAccess.file_exists(CHAT_MODEL_DEST):
		print("✅ Dumped file exists: ", CHAT_MODEL_DEST)
		# Set the model path to the dumped version
		$"../ChatModel".model_path = CHAT_MODEL_DEST
		print("Model path set to: ", CHAT_MODEL_DEST)
	else:
		print("❌ Dumped file NOT found: ", CHAT_MODEL_DEST)
		print("Falling back to original model path: ", CHAT_MODEL_PATH)
		# Fallback to original model path
		$"../ChatModel".model_path = CHAT_MODEL_PATH
	
	# Initialize the chat system
	initialize_chat_system()


func initialize_chat_system():
	$"../Loading/VBox/Stage".text = "Initializing chat system..."
	$"../Loading/VBox/Progress".value = 100
	
	# Start the chat worker
	start_worker()
	
	# Hide loading screen
	$"../Loading".visible = false
	
	print("Chat system ready!")

func _on_load_model_pressed():
	# Fallback button for manual loading
	load_model_for_mobile()
