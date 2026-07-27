# Contributing

## Local Setup

1. Open the package in Xcode or use `swift build`.
2. Grant Accessibility permission to the app.
3. Run the test suite before sending changes.

## Code Rules

- keep files small and focused
- avoid force unwraps
- prefer protocols for engines and stores
- keep logic local-only
- update tests with behavior changes

## Test Coverage

Core coverage should include:

- motion analysis
- prediction
- ranking
- profile loading
- Bezier generation
- metrics persistence
