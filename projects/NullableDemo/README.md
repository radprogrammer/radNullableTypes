# NullableDemo

A short console tour of **radNullableTypes**, in two parts:

1. `TNullable<T>` basics -- the two-state null / value case.
2. `TTriState<T>` as a JSON Merge Patch payload -- the headline, showing **omit**,
   **null** and **value** on the wire, which a two-state nullable cannot express.

It uses only the RTL plus the two library units, so it is also the probe the release gate
compiles on every supported Delphi version: the test project needs DUnitX, which the
portable toolchains do not carry, while this one needs nothing beyond `source/`.

## Build

No `.dproj` -- this is a bare `.dpr`, built with DCC rather than MSBuild. Against the
installed toolchain:

```
pwsh -Command "Invoke-DelphiBuild -ProjectFile projects\NullableDemo\NullableDemo.dpr -Platform Win64 -Configuration Release -BuildEngine DCCBuild -ExeOutputDir Win64 -DcuOutputDir Win64\dcu"
```

Produces `projects\NullableDemo\Win64\NullableDemo.exe`. Swap `Win64` for `Win32` for the
32-bit build. The toolchain's own `dcc32.cfg` is left in place (no `-NoConfig`) so the RTL
search paths come from the installed Delphi; the `uses` clause reaches the library through
`'..\..\source\radNullable.pas'`, which resolves because DCC runs with the project folder
as its working directory.

Against an older version, add `-ToolchainRootDir` and the per-era RTL path -- see
`tools/tag-release.ps1`, whose cross-version precondition does exactly that.

## Run

```
projects\NullableDemo\Win64\NullableDemo.exe
```

Abridged output:

```
radNullableTypes demo
---------------------

...

  emitted PATCH body: {"email":"a@b.c","phone":null}

Done.
```

## Exit code and the `Readln`

Two behaviours matter if you automate this:

- **It does not wait for input unless a debugger is attached.** The trailing `Readln` is
  guarded by `DebugHook <> 0`, so the demo runs to completion and exits under a pipeline
  (#22). Press Enter to dismiss it when running from the IDE.
- **It exits 1 if the tour raises.** The top-level handler prints the exception and sets
  `ExitCode`. It used to print and exit 0, which made a failed demo byte-identical to a
  successful one for anything reading the process status -- the same defect #43 fixed in
  the test runner, and it would have made the release gate's `Run` step a check that cannot
  fail (#35).

Both are what let `delphici-release.json` build **and run** the demo as part of the gate
rather than merely compiling it.
