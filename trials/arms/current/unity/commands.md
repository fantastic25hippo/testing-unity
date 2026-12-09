# Unity CLI commands

## Checks

```bash
which unity && unity --version
unity auth status
unity editors
unity releases
```

## Drive a running Editor

```bash
cd <project>
unity pipeline install
unity status
unity command
unity command eval --code 'Debug.Log("hello");'
```

- `--project-path <path>` targets one Editor when several are running.
- Exit code 12 = no Editor answering.
- Search commands: `unity commands --grep <term>` or `unity command --query <term>`.

## Agent verification

```bash
unity command console status
unity command console get -- --since <cursor> --level error
unity command editor.playmode start
unity test --mode EditMode
unity command capture_game_view --width 1920 --height 1080 --save_path Screenshots/check.png
unity command screenshot --view game
```

## Practical

```bash
unity doctor
unity env
unity projects size
unity self-update --check
```

- `--format json` for structured or large output; human format for small flat results.
