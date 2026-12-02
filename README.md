# `rejit`

Pure x86_64 Linux GAS assembly **regex-to-native-x86_64 JIT compiler library** (`kind = "lib"`, zero libc, powered by [`jit`](https://github.com/asmrsh/jit)).

## Supported Regex Features

Every pattern is compiled at runtime into W^X native x86_64 machine code:
- Literal characters, `.` (any non-NUL byte)
- `^` (start anchor) and `$` (end anchor)
- Shorthand classes: `\d`, `\w`, `\s`, and escaped literals `\.` `\*` `\+` `\?` `\[` `\\`
- Character classes: `[a-z0-9_]` and negated `[^0-9]`
- Quantifiers on any atom: `?` (0 or 1), `*` (0 or more), `+` (1 or more)
- Unanchored substring matching (or anchored when starting with `^`)

## Install & Use

```sh
asmr add rejit
asmr build
```

## Documentation

[Project documentation](https://asmrsh.github.io/rejit/) is generated from the package manifest and assembly source. Run `asmr docs` to open the same reference locally.
