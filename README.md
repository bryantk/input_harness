# Input Harness lab

A Godot 4.8 project holding the `input_harness`, `directional_remap` and `hold_lock` addons, their tests and demos. See [the design](docs/design.md) for how the harness works.

![Holding a direction through a camera cut](docs/camera_demo.gif)
![Three dials driven three ways](docs/dial_demo.gif)

- Harness demo: open the project and press Play.
- Dial demos: open `demo/dial/event_demo.tscn`, `method_demo.tscn`, `hold_lock_demo.tscn` or `side_by_side_demo.tscn` and press F6.
- Camera demo: open `demo/camera/camera_demo.tscn` and press F6. Hold a direction, then press C to cut.
- Tests: `godot --headless --path . res://tests/run_tests.tscn`
- Dial tests: `godot --headless --path . --fixed-fps 60 res://tests/run_dial_tests.tscn`
- Hold lock tests: `godot --headless --path . --fixed-fps 60 res://tests/run_hold_lock_tests.tscn`
- Benchmark: `godot --headless --path . res://tests/benchmark.tscn`

Copy only the addon folders you need into other projects. Each has its own README.

## License

[MIT](LICENSE)
