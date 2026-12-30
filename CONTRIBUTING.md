# Contributing to radNullableTypes

Thanks for looking at this project!

## Pull requests are not accepted

This repository does not accept pull requests.

It is maintained by a single author against a specific, written design direction --
the invariants in [`docs/dev-note--design-invariants.md`](docs/dev-note--design-invariants.md)
are the contract the code is held to, and changes are made against that document
rather than merged in from outside.

This is a stated policy rather than a technical restriction, and it needs no
justification beyond being the maintainer's choice. A pull request opened here will be
closed unmerged regardless of its quality -- please don't spend your time on one.

## Issues are the right channel

Issues are welcome and they get read. They are the recommended way to raise anything.

Particularly useful:

- **Bug reports** -- wrong results, a leak, a crash, something that contradicts the
  documentation.
- **Questions about intended behaviour** -- if the docs left you guessing, that is a
  documentation bug worth reporting.
- **Portability reports** -- a compile failure on a supported Delphi version or
  platform.
- **Feature requests** -- no promises, but a concrete use case is genuinely useful
  input, and several shipped features started as one.
- **"Used in" reports** -- tell me where you are using these units. Knowing which
  parts are depended on, and which Delphi versions are really in the field, is what
  informs compatibility decisions. A link is optional, since most Delphi work is
  commercial or in-house with nothing public to point at, and entries are only listed
  in the README if you say you are happy for them to be.

Please include:

- Your Delphi version and target platform (for example "12 Athens, Win64").
- The library version -- the `Version` constant in
  [`source/radNullable.Info.pas`](source/radNullable.Info.pas).
- A minimal snippet that reproduces the problem. Smaller is genuinely better; most
  issues here can be shown in a dozen lines.
- What you expected, and what actually happened.

## Before filing a bug

Please skim [`docs/dev-note--design-invariants.md`](docs/dev-note--design-invariants.md).
Several behaviours that look like bugs are deliberate, and that file records why:

- `null = null` is **True**, and null sorts *below* every value (I-5). This is .NET
  `Nullable<T>` parity, deliberately not SQL three-valued logic.
- Unwrapping to a bare `T` is always an explicit cast, never implicit (I-3).
- `TNullable<T>` has exactly two states. Telling "field omitted" from "field
  explicitly null" is `TTriState<T>`'s job, not a wider nullable (I-9, I-13).
- Using a nullable as a dictionary key requires the supplied comparer (I-8).
- Every conversion failure raises `ENullableConversion`, never a raw `EInvalidCast`
  (I-14).

If you think one of the invariants is itself wrong, say so in an issue. That is a
useful conversation to have -- it just needs to happen before the code changes, which
is also the rule the maintainer follows.

## Building the tests

The DUnitX suite lives under `test/`. It needs
[DUnitX](https://github.com/radprogrammer/Fork_DUnitX) on your library path. Pass the
`CI` define when building headless so the TestInsight runner is not activated.

With the RAD Studio environment set up (`rsvars.bat`), from **cmd.exe**:

```
msbuild test\radNullable.Tests.dproj /t:Build /p:Platform=Win64 /p:Config=Debug /p:DCC_Define="DEBUG;CI"
```

From **PowerShell**, single-quote the whole switch so the inner quotes survive MSBuild's
argument parsing:

```
msbuild test\radNullable.Tests.dproj /t:Build /p:Platform=Win64 /p:Config=Debug '/p:DCC_Define="DEBUG;CI"'
```

Restate the configuration's own define (`DEBUG`, or `RELEASE` for a Release build). A
command-line `/p:` sets a global property that overrides the project's
`<DCC_Define>DEBUG;$(DCC_Define)</DCC_Define>` entirely, so the `$(DCC_Define)`
self-reference does not expand -- it reaches the compiler literally, as `-D$;CI`.

## Licence

MIT -- see [`LICENSE`](LICENSE).

To be clear about what the no-PR policy does and does not mean: using, copying,
forking and adapting this code is explicitly fine, and that is exactly what the
licence is for. If you want it to behave differently, fork it and make it yours. Only
*upstream* contribution is closed, not reuse.