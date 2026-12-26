use std::path::Path;

pub trait Host {
    fn os(&self) -> String;
    fn has_bin(&self, name: &str) -> bool;
    fn has_env(&self, name: &str) -> bool;
}

pub struct SystemHost;

impl Host for SystemHost {
    fn os(&self) -> String {
        std::env::consts::OS.to_string()
    }

    fn has_bin(&self, name: &str) -> bool {
        let Some(paths) = std::env::var_os("PATH") else {
            return false;
        };
        std::env::split_paths(&paths).any(|dir| is_executable(&dir.join(name)))
    }

    fn has_env(&self, name: &str) -> bool {
        std::env::var_os(name).is_some_and(|v| !v.is_empty())
    }
}

#[cfg(unix)]
fn is_executable(path: &Path) -> bool {
    use std::os::unix::fs::PermissionsExt;
    std::fs::metadata(path)
        .map(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
        .unwrap_or(false)
}

#[cfg(not(unix))]
fn is_executable(path: &Path) -> bool {
    path.is_file()
}

#[cfg(test)]
pub(crate) mod fakes {
    use super::Host;

    pub struct FakeHost {
        pub os: String,
        pub bins: Vec<String>,
        pub env: Vec<String>,
    }

    impl FakeHost {
        pub fn new(os: &str, bins: &[&str], env: &[&str]) -> Self {
            Self {
                os: os.to_string(),
                bins: bins.iter().map(|s| s.to_string()).collect(),
                env: env.iter().map(|s| s.to_string()).collect(),
            }
        }
    }

    impl Host for FakeHost {
        fn os(&self) -> String {
            self.os.clone()
        }
        fn has_bin(&self, name: &str) -> bool {
            self.bins.iter().any(|b| b == name)
        }
        fn has_env(&self, name: &str) -> bool {
            self.env.iter().any(|e| e == name)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn system_host_reports_known_os_and_missing_things() {
        let host = SystemHost;
        assert!(!host.os().is_empty());
        assert!(!host.has_bin("definitely-not-a-real-binary-nuplug"));
        assert!(!host.has_env("NUPLUG_DEFINITELY_UNSET_VAR"));
    }
}
