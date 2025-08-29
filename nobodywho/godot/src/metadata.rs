use serde::{Deserialize, Serialize};
use std::path::Path;
use godot::classes::FileAccess;
use godot::classes::file_access::ModeFlags;

#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct FileMetadata {
    pub size: u64,
    pub modified: u64,
    pub filename: String,
}

#[derive(Serialize, Deserialize, Debug, Default)]
pub struct StoredMetadata {
    pub dumped_models: std::collections::HashMap<String, FileMetadata>,
}

impl FileMetadata {
    pub fn from_path(path: &str) -> Option<Self> {
        if !FileAccess::file_exists(path) {
            return None;
        }

        let file = FileAccess::open(path, ModeFlags::READ)?;
        let size = file.get_length() as u64;
        let modified = FileAccess::get_modified_time(path) as u64;
        let filename = Path::new(path).file_name()?.to_string_lossy().to_string();

        Some(FileMetadata {
            size,
            modified,
            filename,
        })
    }
}

pub fn load_metadata(metadata_path: &str) -> StoredMetadata {
    if !FileAccess::file_exists(metadata_path) {
        return StoredMetadata::default();
    }

    let file = match FileAccess::open(metadata_path, ModeFlags::READ) {
        Some(f) => f,
        None => return StoredMetadata::default(),
    };

    match serde_json::from_str(&file.get_as_text().to_string()) {
        Ok(metadata) => metadata,
        Err(_) => StoredMetadata::default(),
    }
}

pub fn save_metadata(metadata_path: &str, metadata: &StoredMetadata) {
    if let Ok(json) = serde_json::to_string_pretty(metadata) {
        if let Some(mut file) = FileAccess::open(metadata_path, ModeFlags::WRITE) {
            file.store_string(json.as_str());
        }
    }
}

pub fn should_dump_model(
    source_path: &str,
    dest_path: &str,
    metadata_path: &str,
    model_key: &str,
) -> bool {
    let mut stored_metadata = load_metadata(metadata_path);
    
    // Get current source metadata
    let source_metadata = match FileMetadata::from_path(source_path) {
        Some(metadata) => metadata,
        None => return true, // Should dump if we can't read source metadata
    };

    // Check if destination exists and metadata matches source
    let should_dump = !FileAccess::file_exists(dest_path) || 
        stored_metadata.dumped_models.get(model_key)
            .map(|stored| {
                stored.size != source_metadata.size ||
                stored.modified != source_metadata.modified ||
                stored.filename != source_metadata.filename
            })
            .unwrap_or(true);

    if should_dump {
        // Save new metadata using source file's metadata
        stored_metadata.dumped_models.insert(model_key.to_string(), source_metadata);
        save_metadata(metadata_path, &stored_metadata);
    }

    should_dump
}

pub struct ModelLoader {
    source_path: String,
    dest_path: String,
    dump_progress: std::sync::Arc<std::sync::atomic::AtomicU32>,
    dump_completed: std::sync::Arc<std::sync::atomic::AtomicBool>,
    dump_thread: Option<std::thread::JoinHandle<()>>,
}

impl ModelLoader {
    pub fn new(source_path: String, dest_path: String) -> Self {
        Self {
            source_path,
            dest_path,
            dump_progress: std::sync::Arc::new(std::sync::atomic::AtomicU32::new(0)),
            dump_completed: std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false)),
            dump_thread: None,
        }
    }

    pub fn start_loading(&mut self) {
        let source_path = self.source_path.clone();
        let dest_path = self.dest_path.clone();
        let progress = self.dump_progress.clone();
        let completed = self.dump_completed.clone();
        
        self.dump_thread = Some(std::thread::spawn(move || {
            use std::sync::atomic::Ordering;
            use tracing::{error, info};
            
            // Check if source file exists
            if !FileAccess::file_exists(&source_path) {
                error!("Source file does not exist: {}", source_path);
                return;
            }

            // Open source file using Godot's FileAccess
            let file_source = FileAccess::open(&source_path, ModeFlags::READ);
            let file_source = match file_source {
                Some(f) => f,
                None => {
                    error!("Failed to open source file for reading: {}", source_path);
                    return;
                }
            };

            // Open destination file using Godot's FileAccess
            let file_dest = FileAccess::open(&dest_path, ModeFlags::WRITE);
            let mut file_dest = match file_dest {
                Some(f) => f,
                None => {
                    error!("Failed to open destination file for writing: {}", dest_path);
                    return;
                }
            };

            // Get file length using Godot's API
            let length = file_source.get_length() as u64;
            let mut total_bytes_written = 0;
            let chunk_size: i64 = 8192;
            
            info!("Starting to dump file of size: {} bytes", length);
            
            while total_bytes_written < length {
                let bytes_left = length - total_bytes_written;
                let to_read = std::cmp::min(bytes_left as i64, chunk_size);
                
                // Read chunk using Godot's API
                let buffer = file_source.get_buffer(to_read);
                if buffer.is_empty() {
                    error!("Failed to read chunk at position: {}", total_bytes_written);
                    break;
                }

                // Write chunk using Godot's API
                file_dest.store_buffer(&buffer);
                total_bytes_written += buffer.len() as u64;
                
                // Store progress as integer percentage (0-100)
                let progress_pct = ((total_bytes_written as f64 / length as f64) * 100.0) as u32;
                progress.store(progress_pct, Ordering::Relaxed);
            }

            if total_bytes_written < length {
                error!("Warning: Only dumped {} of {} bytes", total_bytes_written, length);
                return;
            }
            
            info!("Successfully dumped all {} bytes", length);
            completed.store(true, Ordering::Relaxed);
        }));
    }

    pub fn is_completed(&self) -> bool {
        self.dump_completed.load(std::sync::atomic::Ordering::Relaxed)
    }

    pub fn get_progress(&self) -> f32 {
        self.dump_progress.load(std::sync::atomic::Ordering::Relaxed) as f32 / 100.0
    }

    pub fn wait_for_completion(&mut self) {
        if let Some(thread) = self.dump_thread.take() {
            thread.join().unwrap();
        }
    }
}

