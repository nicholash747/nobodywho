use godot::prelude::*;
use godot::classes::{INode, ProjectSettings, FileAccess, file_access::ModeFlags};
use crate::metadata::{should_dump_model, ModelLoader};
use tracing::{error, info};

#[derive(GodotClass)]
#[class(base=Node)]
/// Extension class that adds mobile loading capabilities to existing NobodyWhoModel nodes.
/// This can be used as a child node of NobodyWhoModel to add async loading functionality.
pub struct NobodyWhoModelExtension {
    base: Base<Node>,
}

#[godot_api]
impl INode for NobodyWhoModelExtension {
    fn init(base: Base<Node>) -> Self {
        Self { base }
    }
}

#[godot_api]
impl NobodyWhoModelExtension {
    #[signal]
    fn progress_changed(progress: f32);

    #[signal]
    fn loading_completed();

    #[signal]
    fn model_ready();

    #[func]
    /// Loads the parent NobodyWhoModel asynchronously for mobile platforms.
    /// The parent model's model_path will be used as the source, and it will be
    /// dumped to a corresponding path in user://
    fn load_parent_model_async(&mut self) {
        // Get the parent node (should be a NobodyWhoModel)
        let Some(parent) = self.base().get_parent() else {
            error!("NobodyWhoModelExtension has no parent node");
            return;
        };

        // Try to get the model_path property from the parent
        let variant = parent.get("model_path");
        let source_path = match variant.try_to::<GString>() {
            Ok(path) => path.to_string(),
            Err(_) => {
                error!("Parent node's model_path is not a valid string or doesn't exist");
                return;
            }
        };

        // Generate destination path in user://
        let filename = std::path::Path::new(&source_path)
            .file_name()
            .and_then(|f| f.to_str())
            .unwrap_or("model.gguf");
        
        let dest_path = format!("user://dumped_{}", filename);
        
        info!("Loading model from {} to {}", source_path, dest_path);

        // Start the async loading process
        self.load_model_async_internal(source_path.into(), dest_path.into(), true);
    }

    #[func]
    /// Loads a model asynchronously and optionally updates the parent's model_path
    fn load_model_async_with_update(&mut self, source_path: GString, dest_path: GString, update_parent_path: bool) {
        self.load_model_async_internal(source_path, dest_path, update_parent_path);
    }

    fn load_model_async_internal(&mut self, source_path: GString, dest_path: GString, update_parent_path: bool) {
        // Convert GString to String for Path operations
        let source_path_str: String = source_path.to_string();
        let dest_path_str: String = dest_path.to_string();
        
        // Create a unique key for this model based on its destination path
        let model_key = if let Some(filename) = std::path::Path::new(&dest_path_str).file_name() {
            filename.to_string_lossy().to_string()
        } else {
            "unknown_model".to_string()
        };

        // Check if source file exists using Godot's FileAccess
        let source_exists = FileAccess::file_exists(&source_path);

        if !source_exists {
            error!("Source file does not exist: {}", source_path_str);
            return;
        }

        // Get project settings for metadata path
        let project_settings = ProjectSettings::singleton();
        let metadata_path = project_settings.globalize_path("user://model_metadata.json").to_string();

        // Check if we need to dump the model based on metadata
        if !should_dump_model(&source_path_str, &dest_path_str, &metadata_path, &model_key) {
            // Model is up to date, update parent path if needed and emit completion
            info!("Model {} is up to date, skipping dump", model_key);
            
            if update_parent_path {
                self.update_parent_model_path(&dest_path_str);
            }
            
            self.base_mut().emit_signal("loading_completed", &[]);
            self.base_mut().emit_signal("model_ready", &[]);
            return;
        }

        // Create loader with paths
        let mut loader = ModelLoader::new(source_path.to_string(), dest_path.to_string());
        let instance_id = self.base().instance_id();
        let dest_path_for_thread = dest_path_str.clone();
        
        // Start a thread to monitor the loader's progress
        std::thread::spawn(move || {
            // Start the actual loading process
            loader.start_loading();
            
            let mut last_progress = -1.0;
            let mut stall_count = 0;
            
            // Monitor progress
            while !loader.is_completed() {
                let progress = loader.get_progress() * 100.0; // Convert back to percentage
                
                // Only emit if progress has changed
                if progress != last_progress {
                    let mut obj = Gd::<NobodyWhoModelExtension>::from_instance_id(instance_id);
                    obj.emit_signal("progress_changed", &[Variant::from(progress)]);
                    last_progress = progress;
                    stall_count = 0;
                } else {
                    stall_count += 1;
                    // If progress hasn't changed for 50 checks (5 seconds), assume something went wrong
                    if stall_count > 50 {
                        let mut obj = Gd::<NobodyWhoModelExtension>::from_instance_id(instance_id);
                        obj.emit_signal("loading_completed", &[]);
                        return;
                    }
                }
                
                std::thread::sleep(std::time::Duration::from_millis(100));
            }
            
            // Wait for the loader thread to complete
            loader.wait_for_completion();
            
            // Update parent model path and emit completion
            let mut obj = Gd::<NobodyWhoModelExtension>::from_instance_id(instance_id);
            
            if update_parent_path {
                obj.bind_mut().update_parent_model_path(&dest_path_for_thread);
            }
            
            obj.emit_signal("loading_completed", &[]);
            obj.emit_signal("model_ready", &[]);
        });
    }

    fn update_parent_model_path(&self, new_path: &str) {
        if let Some(mut parent) = self.base().get_parent() {
            parent.set("model_path", &Variant::from(GString::from(new_path)));
            info!("Updated parent model_path to: {}", new_path);
        }
    }

    #[func]
    /// Gets the current progress of any ongoing loading operation
    fn get_loading_progress(&self) -> f32 {
        // This is a simple implementation - in a real scenario you might want to store
        // the loader reference to query its progress
        0.0
    }
}
