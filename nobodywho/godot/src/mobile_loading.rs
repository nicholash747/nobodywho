use godot::prelude::*;
use godot::classes::{INode, ProjectSettings, FileAccess, file_access::ModeFlags};
use crate::metadata::{should_dump_model, ModelLoader};
use tracing::{error, info};

#[derive(GodotClass)]
#[class(base=Node)]
/// Mobile model loading extension for NobodyWho models.
/// This node handles asynchronous model loading for mobile platforms by dumping
/// models from res:// to user:// directory with progress tracking.
pub struct NobodyWhoMobileLoader {
    base: Base<Node>,
}

#[godot_api]
impl INode for NobodyWhoMobileLoader {
    fn init(base: Base<Node>) -> Self {
        Self { base }
    }
}

#[godot_api]
impl NobodyWhoMobileLoader {
    #[signal]
    fn progress_changed(progress: f32);

    #[signal]
    fn loading_completed();

    #[func]
    /// Asynchronously loads a model from the source path to the destination path.
    /// Emits progress_changed signal with progress (0-100) and loading_completed when done.
    /// 
    /// Parameters:
    /// - source_path: Path to the model in res:// (e.g., "res://model.gguf")
    /// - dest_path: Path to dump the model in user:// (e.g., "user://dumped_model.gguf")
    fn load_model_async(&mut self, source_path: GString, dest_path: GString) {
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
            // Model is up to date, emit completion immediately
            info!("Model {} is up to date, skipping dump", model_key);
            self.base_mut().emit_signal("loading_completed", &[]);
            return;
        }

        // Create loader with paths
        let mut loader = ModelLoader::new(source_path.to_string(), dest_path.to_string());
        let instance_id = self.base().instance_id();
        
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
                    let mut obj = Gd::<NobodyWhoMobileLoader>::from_instance_id(instance_id);
                    obj.emit_signal("progress_changed", &[Variant::from(progress)]);
                    last_progress = progress;
                    stall_count = 0;
                } else {
                    stall_count += 1;
                    // If progress hasn't changed for 50 checks (5 seconds), assume something went wrong
                    if stall_count > 50 {
                        let mut obj = Gd::<NobodyWhoMobileLoader>::from_instance_id(instance_id);
                        obj.emit_signal("loading_completed", &[]);
                        return;
                    }
                }
                
                std::thread::sleep(std::time::Duration::from_millis(100));
            }
            
            // Wait for the loader thread to complete
            loader.wait_for_completion();
            
            // Emit completion signal
            let mut obj = Gd::<NobodyWhoMobileLoader>::from_instance_id(instance_id);
            obj.emit_signal("loading_completed", &[]);
        });
    }

    #[func]
    /// Checks if a model needs to be dumped (i.e., doesn't exist or is outdated)
    fn needs_dump(&self, source_path: GString, dest_path: GString) -> bool {
        let source_path_str: String = source_path.to_string();
        let dest_path_str: String = dest_path.to_string();
        
        let model_key = if let Some(filename) = std::path::Path::new(&dest_path_str).file_name() {
            filename.to_string_lossy().to_string()
        } else {
            "unknown_model".to_string()
        };

        let project_settings = ProjectSettings::singleton();
        let metadata_path = project_settings.globalize_path("user://model_metadata.json").to_string();

        should_dump_model(&source_path_str, &dest_path_str, &metadata_path, &model_key)
    }

    #[func]
    /// Utility function to get the user:// directory path for a model filename
    fn get_user_model_path(&self, filename: GString) -> GString {
        let project_settings = ProjectSettings::singleton();
        project_settings.globalize_path(&format!("user://{}", filename.to_string())).into()
    }
}

