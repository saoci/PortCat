use std::{env, path::PathBuf, process::Command};

fn main() {
    assert_eq!(
        env::var("CARGO_CFG_TARGET_OS").unwrap(),
        "macos",
        "PortCat requires macOS"
    );
    let arch = match env::var("CARGO_CFG_TARGET_ARCH").unwrap().as_str() {
        "aarch64" => "arm64",
        "x86_64" => "x86_64",
        _ => panic!("unsupported macOS architecture"),
    };
    let target = env::var("MACOSX_DEPLOYMENT_TARGET").unwrap_or_else(|_| "13.0".into());
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    println!("cargo:rerun-if-env-changed=MACOSX_DEPLOYMENT_TARGET");
    println!("cargo:rerun-if-changed=native");
    let mut sources = vec![
        "proc.c",
        "Face.m",
        "Icons.m",
        "Views.m",
        "Popover.m",
        "Widget.m",
        "App.m",
    ];
    if env::var_os("CARGO_FEATURE_UI_CHECK").is_some() {
        sources.push("../tests/Render.m");
        println!("cargo:rerun-if-changed=tests/Render.m");
    }
    let bridge = out.join("Reload.o");
    let status = Command::new("xcrun")
        .args(["swiftc", "-target", &format!("{arch}-apple-macosx{target}")])
        .args(["-parse-as-library", "-Osize", "-whole-module-optimization"])
        .args(["-c", "native/Reload.swift", "-o"])
        .arg(&bridge)
        .status()
        .expect("Install Swift using the Apple Command Line Tools");
    assert!(status.success(), "Failed to compile the WidgetKit bridge");
    println!("cargo:rustc-link-arg-bin=portcat={}", bridge.display());
    println!("cargo:rustc-link-arg-bin=portcat=-L/usr/lib/swift");
    for name in sources {
        let obj = out.join(format!("{}.o", name.rsplit('/').next().unwrap()));
        let mut cc = Command::new("xcrun");
        cc.args([
            "clang",
            "-arch",
            arch,
            "-Oz",
            "-flto",
            "-Wall",
            "-Wextra",
            "-Werror",
            "-fvisibility=hidden",
            "-fno-unwind-tables",
            "-fno-asynchronous-unwind-tables",
        ]);
        if name.ends_with(".m") {
            cc.args(["-fobjc-arc", "-fblocks"]);
        }
        let ok = cc
            .arg(format!("-mmacosx-version-min={target}"))
            .arg("-c")
            .arg(format!("native/{name}"))
            .arg("-o")
            .arg(&obj)
            .status()
            .expect("Install the Apple command line tools with xcode-select --install");
        assert!(ok.success(), "Failed to compile {name}");
        println!("cargo:rustc-link-arg-bin=portcat={}", obj.display());
    }
    if arch == "arm64" {
        println!("cargo:rustc-link-arg-bin=portcat=-Wl,-objc_stubs_small");
    }
    for lib in ["AppKit", "CoreGraphics", "Foundation", "ServiceManagement"] {
        println!("cargo:rustc-link-lib=framework={lib}");
    }
    println!("cargo:rustc-link-lib=System");
}
