use auphen_core::Config;
use std::path::PathBuf;

pub const TEMPLATE: &str = "\
# Auphen settings. Changes apply the next time Auphen starts.

# How freely you can move: 0 full hand, 1 one hand, 2 thumb or ankle, 3 elbow or shoulder
mobility = 1

# How much your pointer shakes: 0 steady, 1 a little, 2 often, 3 strongly
shake = 1

# Add more help automatically when the pointer shakes more than the level above
adapt_to_tremor = true

# Ask twice before risky buttons such as Delete and Send
confirm_risky = true

# The most paths to show at once
maximum_targets = 24
";

pub fn path() -> Option<PathBuf> {
    let base = if cfg!(windows) {
        std::env::var_os("APPDATA").map(PathBuf::from)
    } else {
        std::env::var_os("XDG_CONFIG_HOME")
            .map(PathBuf::from)
            .or_else(|| std::env::var_os("HOME").map(|home| PathBuf::from(home).join(".config")))
    };
    base.map(|dir| dir.join("auphen").join("config.toml"))
}

/// Reads the settings, creating the file with comments the first time.
pub fn load() -> Config {
    let Some(path) = path() else { return Config::default() };
    match std::fs::read_to_string(&path) {
        Ok(text) => parse(&text),
        Err(_) => {
            if let Some(dir) = path.parent() {
                let _ = std::fs::create_dir_all(dir);
            }
            let _ = std::fs::write(&path, TEMPLATE);
            Config::default()
        }
    }
}

fn parse(text: &str) -> Config {
    let mut config = Config::default();
    for line in text.lines() {
        let line = line.split('#').next().unwrap_or_default();
        let Some((key, value)) = line.split_once('=') else { continue };
        let (key, value) = (key.trim(), value.trim());
        let known = match key {
            "mobility" => value.parse().ok().filter(|v| *v <= 3).map(|v| config.mobility = v),
            "shake" => value.parse().ok().filter(|v| *v <= 3).map(|v| config.jerk = v),
            "adapt_to_tremor" => value.parse().ok().map(|v| config.adapt_to_tremor = v),
            "confirm_risky" => value.parse().ok().map(|v| config.confirm_risky = v),
            "maximum_targets" => value.parse().ok().filter(|v| *v >= 1).map(|v| config.maximum_targets = v),
            _ => None,
        };
        if known.is_none() {
            eprintln!("auphen: ignoring setting \"{}\"", line.trim());
        }
    }
    config
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn template_matches_the_defaults() {
        assert_eq!(parse(TEMPLATE), Config::default());
    }

    #[test]
    fn bad_values_keep_the_default() {
        let config = parse("shake = 9\nmobility = 2 # comment\nconfirm_risky = false\nnonsense");
        assert_eq!((config.jerk, config.mobility, config.confirm_risky), (1, 2, false));
    }
}
