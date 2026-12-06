# Releases

- Keep the interface, messages, documentation, settings comments and release notes in English.
- Edit and test the working copy in the project root. Give each published release its own version folder. Preserve existing folders as historical snapshots.
- Run New-Version.ps1 with a separate English entry for each change. Continue the 0.x sequence in numerical order. Each release includes a cumulative CHANGELOG.md with the date, time and time zone.
- Add the new version to the README.md index and update the links to the current release.
- Keep the shared FFmpeg executable in the project root. Create an NTFS hard link named ffmpeg.exe beside the batch file in every version folder.
