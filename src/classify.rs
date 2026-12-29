//! Offline heuristics. Never probe a port to decide what speaks HTTP.
#[derive(Clone, Copy, Debug, Default)]
pub struct Kind {
    pub label: &'static str,
    pub dev: bool,
    pub web: bool,
    pub tls: bool,
    pub project: bool,
}

fn node(name: &str) -> bool {
    matches!(name, "node" | "nodejs" | "bun" | "deno")
}
fn python(name: &str) -> bool {
    name.eq_ignore_ascii_case("python")
        || name.starts_with("python3")
        || matches!(name, "python2" | "uvicorn" | "gunicorn")
}

pub fn uses_args(name: &str) -> bool {
    node(name) || python(name) || matches!(name, "ruby" | "php" | "java")
}

fn has_arg(args: &[u8], names: &[&str]) -> bool {
    args.split(|&b| b == 0).take(20).any(|arg| {
        let filename = arg.rsplit(|&b| b == b'/').next().unwrap_or_default();
        names.iter().any(|name| name.as_bytes() == filename)
    })
}

fn node_kind(name: &str, args: &[u8]) -> &'static str {
    for (kind, bins) in [
        ("Vite", &["vite", "vite.js", "vite.mjs"][..]),
        ("Next.js", &["next", "next-server"]),
        ("Astro", &["astro", "astro.js", "astro.mjs"]),
        ("Nuxt", &["nuxt", "nuxt.mjs", "nuxi", "nuxi.mjs"]),
        ("Angular", &["ng", "ng.js"]),
        ("Webpack", &["webpack", "webpack.js", "webpack-dev-server"]),
        ("React", &["react-scripts", "react-scripts.js"]),
        ("Storybook", &["storybook", "storybook.js"]),
    ] {
        if has_arg(args, bins) {
            return kind;
        }
    }
    if args.starts_with(b"next-server ") {
        return "Next.js";
    }
    match name {
        "bun" => "Bun",
        "deno" => "Deno",
        _ => "Node.js",
    }
}

pub fn classify(name: &str, exe: &str, args: &[u8], port: u16) -> Kind {
    let data = match name {
        "postgres" | "postmaster" => "PostgreSQL",
        "redis-server" | "redis-stack-server" => "Redis",
        "valkey-server" => "Valkey",
        "mysqld" => "MySQL",
        "mariadbd" => "MariaDB",
        "mongod" | "mongos" => "MongoDB",
        "memcached" => "Memcached",
        "minio" => "MinIO",
        _ => "",
    };
    if !data.is_empty() {
        return Kind {
            label: data,
            dev: true,
            ..Kind::default()
        };
    }

    let label = match name {
        n if n.starts_with("next-server") => "Next.js",
        "vite" => "Vite",
        "astro" => "Astro",
        n if node(n) => node_kind(name, args),
        n if python(n) => {
            if has_arg(args, &["uvicorn", "uvicorn.main"]) {
                "Uvicorn"
            } else if has_arg(args, &["gunicorn"]) {
                "Gunicorn"
            } else if has_arg(args, &["flask"]) {
                "Flask"
            } else if has_arg(args, &["manage.py"]) {
                "Django"
            } else {
                "Python"
            }
        }
        "ruby" if has_arg(args, &["rails", "puma"]) => "Rails",
        "ruby" => "Ruby",
        "php" | "php-fpm" => "PHP",
        "java" => "Java",
        "elixir" | "beam.smp" => "Erlang",
        "dotnet" => ".NET",
        "rustc" | "cargo" => "Rust",
        "go" => "Go",
        "caddy" => "Caddy",
        "nginx" => "Nginx",
        "httpd" => "Apache",
        "ollama" => "Ollama",
        "hugo" => "Hugo",
        "trunk" => "Trunk",
        _ if exe.contains("/target/debug/") || exe.contains("/target/release/") => "Rust",
        _ if exe.contains("/go-build") && exe.contains("/exe/") => "Go",
        _ => "",
    };
    // Generic desktop applications often listen on the same ports as dev
    // servers (for example ControlCenter on 5000). Never relabel these.
    let common = matches!(port, 80 | 443 | 3000..=3010 | 4000 | 4173 | 4200 | 4321 |
        5000..=5001 | 5173..=5180 | 5500 | 6006 | 8000..=8010 | 8080..=8090 | 8443 | 8888 | 9000);
    let bundled = exe.contains(".app/Contents/")
        || exe.starts_with("/System/")
        || exe.starts_with("/usr/libexec/");
    let dev = !label.is_empty() || (common && !bundled);
    let tls = dev
        && (matches!(port, 443 | 8443)
            || has_arg(args, &["--https", "--experimental-https", "--ssl-certfile"]));
    let web = dev
        && (common
            || matches!(
                label,
                "Vite"
                    | "Astro"
                    | "Next.js"
                    | "Nuxt"
                    | "Angular"
                    | "React"
                    | "Storybook"
                    | "Webpack"
                    | "Uvicorn"
                    | "Gunicorn"
                    | "Flask"
                    | "Django"
                    | "Rails"
                    | "Caddy"
                    | "Nginx"
                    | "Apache"
                    | "Ollama"
                    | "Hugo"
                    | "Trunk"
            )
            || has_arg(args, &["http.server", "SimpleHTTPServer", "-S"])
            || tls);
    Kind {
        label,
        dev,
        web,
        tls,
        project: dev,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recognizes_tools_without_scanning_project_names() {
        for (name, args, expected) in [
            (
                "node",
                "node\0/path/node_modules/vite/bin/vite.js\0",
                "Vite",
            ),
            (
                "node",
                "node\0/project/node_modules/next/dist/bin/next\0",
                "Next.js",
            ),
            ("node", "next-server (v16.1.0)\0", "Next.js"),
            ("node", "node\0/projects/invite/server.js\0", "Node.js"),
            ("node", "node\0/astro/node_modules/.bin/astro\0", "Astro"),
            ("python3.12", "python\0-m\0uvicorn\0", "Uvicorn"),
            ("Python", "python\0manage.py\0runserver\0", "Django"),
            ("redis-server", "", "Redis"),
            ("postgres", "", "PostgreSQL"),
        ] {
            assert_eq!(classify(name, "", args.as_bytes(), 34567).label, expected);
        }
        assert_eq!(
            classify("api", "/dev/app/target/debug/api", b"", 8080).label,
            "Rust"
        );
    }

    #[test]
    fn avoids_opening_non_web_sockets() {
        assert!(!classify("postgres", "", b"", 8080).web);
        assert!(!classify("node", "", b"node\0", 9229).web);
        assert!(
            !classify(
                "ControlCenter",
                "/System/Applications/ControlCenter.app/Contents/MacOS/ControlCenter",
                b"",
                5000
            )
            .dev
        );
        let http = classify("python3", "", b"python3\0-m\0http.server\0", 52829);
        assert_eq!(http.label, "Python");
        assert!(http.dev && http.project && http.web);
        assert_eq!(
            crate::endpoint("127.0.0.1", 52829, http),
            "http://127.0.0.1:52829"
        );
        assert!(classify("node", "", b"node\0vite\0--https\0", 5173).tls);
    }
}
