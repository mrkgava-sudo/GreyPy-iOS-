# GreyPy

A minimal graphite-grey Python development environment for iOS.

## Planned features

- Embedded CPython runtime for real local Python execution
- Source editor and console with stdout/stderr capture
- Debugging controls, breakpoints and variable inspection
- Script and project file management
- Dynamic Island / Live Activities for run status
- Best-effort background execution using supported iOS APIs
- Unsigned iOS build through GitHub Actions

## Current implementation

The initial SwiftUI editor shell and Dynamic Island Live Activity extension
are in place. The Run control is intentionally disabled until the embedded
CPython runtime is integrated; the current UI does not claim to execute Python.

## Build

GitHub Actions generates the Xcode project with XcodeGen and builds an
unsigned iOS app. Signing and installation are handled separately.

## Platform notes

Live Activities require iOS 16.2 or later. A Live Activity displays process
state but does not keep the app process alive or extend iOS background time.
iOS controls background execution, so uninterrupted execution of arbitrary
scripts cannot be guaranteed.
