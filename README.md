# `rejit`

<!-- readmeter:views -->
![README](https://github.com/LIghtJUNction/gh-readmeter/releases/download/portfolio-readmeters/repo-1479941234.gif)![README views (estimated)](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fapi.github.com%2Frepos%2FLIghtJUNction%2Fgh-readmeter%2Freleases%2Fassets%2F872175384&query=%24.download_count&label=README%20%E6%9F%A5%E7%9C%8B%E6%AC%A1%E6%95%B0%EF%BC%88%E4%BC%B0%E7%AE%97%EF%BC%89&style=flat-square&labelColor=24292f&color=087f70)
<!-- /readmeter:views -->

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
