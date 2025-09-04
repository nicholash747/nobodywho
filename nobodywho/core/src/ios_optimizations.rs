use std::sync::OnceLock;
use tracing::{debug, info, warn};

/// iOS device performance tiers based on GPU capabilities
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IOSPerformanceTier {
    /// High-end devices (iPhone 13 Pro and newer, iPad Pro with M1/M2)
    High,
    /// Mid-range devices (iPhone 12/13 base models, iPad Air)
    Mid,
    /// Low-end devices (iPhone SE, older models)
    Low,
}

/// iOS thermal state monitoring (simplified without direct system calls)
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IOSThermalState {
    /// Normal operating temperature
    Nominal,
    /// Slightly elevated temperature
    Fair,
    /// High temperature, performance may be throttled
    Serious,
    /// Very high temperature, significant throttling
    Critical,
}

/// Metal GPU configuration for iOS devices
#[derive(Debug, Clone)]
pub struct MetalGPUConfig {
    pub device_name: String,
    pub performance_tier: IOSPerformanceTier,
    pub max_gpu_layers: u32,
    pub optimal_batch_size: u32,
    pub memory_budget_mb: u64,
    pub supports_unified_memory: bool,
}

/// iOS-specific system information and optimization settings (simplified)
#[derive(Debug, Clone)]
pub struct IOSSystemInfo {
    pub device_model: String,
    pub os_version: String,
    pub physical_memory_gb: f64,
    pub gpu_config: Option<MetalGPUConfig>,
    pub thermal_state: IOSThermalState,
    pub low_power_mode: bool,
}

static IOS_SYSTEM_INFO: OnceLock<IOSSystemInfo> = OnceLock::new();

impl IOSSystemInfo {
    /// Get or initialize the iOS system information
    pub fn get() -> &'static IOSSystemInfo {
        IOS_SYSTEM_INFO.get_or_init(|| {
            #[cfg(target_os = "ios")]
            {
                Self::detect_ios_system()
            }
            #[cfg(not(target_os = "ios"))]
            {
                // Fallback for non-iOS platforms
                Self::default_system_info()
            }
        })
    }

    #[cfg(target_os = "ios")]
    fn detect_ios_system() -> IOSSystemInfo {
        // Simplified iOS detection using available system information
        let device_model = Self::get_device_model_simple();
        let os_version = "iOS".to_string(); // Simplified
        let physical_memory_gb = Self::estimate_physical_memory();
        let gpu_config = Self::create_default_metal_config(&device_model);
        let thermal_state = IOSThermalState::Nominal; // Default to nominal
        let low_power_mode = false; // Default to false

        info!(
            "Detected iOS device with estimated {:.1}GB RAM",
            physical_memory_gb
        );

        if let Some(ref config) = gpu_config {
            info!(
                "Metal GPU config ({:?} tier) - Max layers: {}, Batch size: {}",
                config.performance_tier, config.max_gpu_layers, config.optimal_batch_size
            );
        }

        IOSSystemInfo {
            device_model,
            os_version,
            physical_memory_gb,
            gpu_config,
            thermal_state,
            low_power_mode,
        }
    }

    #[cfg(not(target_os = "ios"))]
    fn default_system_info() -> IOSSystemInfo {
        IOSSystemInfo {
            device_model: "Unknown".to_string(),
            os_version: "Unknown".to_string(),
            physical_memory_gb: 4.0,
            gpu_config: None,
            thermal_state: IOSThermalState::Nominal,
            low_power_mode: false,
        }
    }

    #[cfg(target_os = "ios")]
    fn get_device_model_simple() -> String {
        // Simplified device detection - could be enhanced with device-specific logic
        "iOS Device".to_string()
    }

    #[cfg(target_os = "ios")]
    fn estimate_physical_memory() -> f64 {
        // Conservative estimate for iOS devices - could be enhanced with more sophisticated detection
        // Most modern iOS devices have at least 4GB, many have 6-8GB
        6.0
    }

    #[cfg(target_os = "ios")]
    fn create_default_metal_config(_device_model: &str) -> Option<MetalGPUConfig> {
        // Create reasonable default Metal configuration for iOS
        let device_name = "Apple GPU".to_string();
        
        // Assume mid-tier performance for safety - can be conservative
        let performance_tier = IOSPerformanceTier::Mid;
        
        // Configure based on performance tier
        // Use more conservative batch sizes to avoid token overflow issues
        let (max_gpu_layers, optimal_batch_size, memory_budget_mb) = match performance_tier {
            IOSPerformanceTier::High => (99, 512, 2048),
            IOSPerformanceTier::Mid => (32, 512, 1024),  // Increased from 256 to 512
            IOSPerformanceTier::Low => (16, 256, 512),   // Increased from 128 to 256
        };

        // All modern iOS devices have unified memory
        let supports_unified_memory = true;

        Some(MetalGPUConfig {
            device_name,
            performance_tier,
            max_gpu_layers,
            optimal_batch_size,
            memory_budget_mb,
            supports_unified_memory,
        })
    }
}

/// Get optimized GPU layer count based on current iOS system state
pub fn get_optimized_gpu_layers(base_layers: u32) -> u32 {
    let system_info = IOSSystemInfo::get();
    
    let Some(gpu_config) = &system_info.gpu_config else {
        warn!("No Metal GPU configuration available, using CPU-only");
        return 0;
    };

    let mut optimized_layers = std::cmp::min(base_layers, gpu_config.max_gpu_layers);

    // Adjust based on thermal state
    match system_info.thermal_state {
        IOSThermalState::Nominal => {
            // No adjustment needed
        }
        IOSThermalState::Fair => {
            optimized_layers = (optimized_layers as f32 * 0.9) as u32;
            debug!("Thermal state Fair: reducing GPU layers to {}", optimized_layers);
        }
        IOSThermalState::Serious => {
            optimized_layers = (optimized_layers as f32 * 0.7) as u32;
            warn!("Thermal state Serious: reducing GPU layers to {}", optimized_layers);
        }
        IOSThermalState::Critical => {
            optimized_layers = (optimized_layers as f32 * 0.5) as u32;
            warn!("Thermal state Critical: reducing GPU layers to {}", optimized_layers);
        }
    }

    // Further reduce if in low power mode
    if system_info.low_power_mode {
        optimized_layers = (optimized_layers as f32 * 0.8) as u32;
        debug!("Low power mode: reducing GPU layers to {}", optimized_layers);
    }

    optimized_layers
}

/// Get optimized batch size for the current iOS device
pub fn get_optimized_batch_size() -> u32 {
    // Simple, conservative batch size that should handle most inputs
    // including the 386 token input that was causing the crash
    512
}

/// Check if current device state is suitable for GPU acceleration
pub fn should_use_gpu_acceleration() -> bool {
    let system_info = IOSSystemInfo::get();
    
    // Don't use GPU if no Metal support
    if system_info.gpu_config.is_none() {
        return false;
    }

    // Don't use GPU in critical thermal state
    if system_info.thermal_state == IOSThermalState::Critical {
        warn!("Critical thermal state detected, disabling GPU acceleration");
        return false;
    }

    // Use GPU for all other states
    true
}

/// Get memory budget in MB for model loading
pub fn get_memory_budget_mb() -> u64 {
    let system_info = IOSSystemInfo::get();
    
    let base_budget = if let Some(gpu_config) = &system_info.gpu_config {
        gpu_config.memory_budget_mb
    } else {
        // Conservative default for unknown devices
        512
    };

    // Reduce budget if in low power mode or high thermal state
    let multiplier = match (system_info.low_power_mode, system_info.thermal_state) {
        (true, IOSThermalState::Critical) => 0.5,
        (true, IOSThermalState::Serious) => 0.6,
        (true, _) => 0.8,
        (false, IOSThermalState::Critical) => 0.6,
        (false, IOSThermalState::Serious) => 0.8,
        _ => 1.0,
    };

    (base_budget as f64 * multiplier) as u64
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_ios_system_info_creation() {
        let system_info = IOSSystemInfo::get();
        
        // Should not panic and should have reasonable defaults
        assert!(!system_info.device_model.is_empty());
        assert!(!system_info.os_version.is_empty());
        assert!(system_info.physical_memory_gb > 0.0);
    }

    #[test]
    fn test_optimized_gpu_layers() {
        let layers = get_optimized_gpu_layers(50);
        
        // Should return a reasonable number
        assert!(layers <= 50);
    }

    #[test]
    fn test_optimized_batch_size() {
        let batch_size = get_optimized_batch_size();
        
        // Should return a reasonable batch size
        assert!(batch_size >= 32);
        assert!(batch_size <= 1024);
    }

    #[test]
    fn test_memory_budget() {
        let budget = get_memory_budget_mb();
        
        // Should return a reasonable memory budget
        assert!(budget >= 256);
        assert!(budget <= 4096);
    }
}
