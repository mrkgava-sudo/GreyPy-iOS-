# GreyPy

A minimal graphite-grey Python development environment for iOS.

## Current features

- Embedded CPython 3.13 runtime
- SwiftUI Python editor and syntax highlighting
- Run and Stop controls with stdout/stderr capture
- Import and save Python source files
- Local `Documents/site-packages` search path for additional pure-Python dependencies
- Dynamic Island / Live Activities run status
- Unsigned iOS IPA builds through GitHub Actions

## Runtime notes

GreyPy embeds CPython in the iOS app. The runtime initializes on a serial
execution queue and uses the CPython GIL API when executing code. The app
places its Documents folder and `Documents/site-packages` on Python's import
path so additional modules can be made available locally.

A successful Xcode build confirms compilation and packaging, not that every
Python module or script works on a physical device. Device testing is still
required, especially for native extension modules, networking, SQLite, and
third-party packages.

## Telegram bot compatibility

The runtime is being prepared for ordinary Python bot scripts and their
dependencies. Compatibility depends on each package and its native
dependencies. Pure-Python packages are the most promising; packages requiring
native libraries may need separate iOS builds. Telegram polling or other
long-running network tasks are subject to iOS lifecycle and background
execution limits. GreyPy cannot promise uninterrupted 24/7 bot hosting while
the app is suspended or closed.

## Build

GitHub Actions generates the Xcode project with XcodeGen, downloads the
CPython iOS framework, builds an unsigned app, bundles the Python runtime,
and packages an IPA. Signing and installation are handled separately.

## Platform notes

Live Activities require iOS 16.2 or later and user/device support. A Live
Activity displays process state but does not keep the app process alive or
extend iOS background time. iOS controls background execution, so
uninterrupted execution of arbitrary scripts cannot be guaranteed.
