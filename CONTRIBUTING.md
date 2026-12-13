# Contributing

Issues and pull requests are welcome. For a substantial change, open an issue first to discuss the approach. Please avoid including private screenshots, access links, or other sensitive data in reports.

## Development

Use macOS 14 or later and Xcode or Swift 5.9 or later. Clone the repository, then run:

```sh
swift build
swift test
swift build -c release
```

Describe what changed and how you tested it in your pull request. Changes to screen capture, input, or window management should also be checked manually in an unlocked macOS session when possible; automated tests cannot grant macOS privacy permissions or verify the phone experience.

By submitting a contribution, you agree that it may be distributed under the project's MIT license.
