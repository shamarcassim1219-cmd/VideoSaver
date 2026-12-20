# 4.0.115

Build fix
- GitHub build failed with "RecordLinux is missing implementations ... startStream" (record_linux 0.7.2 vs record_platform_interface 1.6.0).
  pubspec.yaml now overrides record_linux to ^1.3.1. No app or server code changed.
