# Contributing to Visor

Thanks for helping shape the next generation of calm, local-first computer control.

## Development Setup

- **macOS 14+** with Xcode 16+ / Swift 5.10+ (built and tested on Apple Silicon)
- No external Swift, Python, or Node dependencies required

```bash
swift build
./Scripts/build_app.sh
open dist/Visor.app
```

## Running Verification

```bash
# Swift core engine & calibration test
swiftc -o /tmp/visor_selftest \
  Sources/VisorKit/Models.swift \
  Sources/VisorKit/RidgeCalibrator.swift \
  Sources/VisorKit/SignalEngine.swift \
  Tests/selftest.swift && /tmp/visor_selftest

# Python SDK & MCP smoke test
python3 -m py_compile sdk/python/visor_sdk.py sdk/python/example_agent.py mcp/visor_mcp.py
```

## License

By contributing, you agree that your contributions will be licensed under the **Apache License 2.0** (see [LICENSE](LICENSE)).

© 2026 Carolina SI / AI, a DBA of MR Dula Enterprises LLC.
