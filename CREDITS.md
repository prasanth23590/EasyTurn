# Credits

EasyTurn is an **unofficial personal project**. It is not affiliated with, endorsed by, or
supported by KTM AG, Pierer Mobility, or any of their brands. "KTM" is used only to describe the
hardware this app is meant to talk to.

## Protocol and reference implementation

The BCCU dash protocol used here (GATT layout, authentication handshake, payload formats, field
notes) was learned from, and is a Swift re-implementation of, **Navigator Gen3 / OpenDash**:

* Repository: <https://github.com/Pavanayi1/KTM-Nav-GEN3>
* Reference commit: `f5f5bef`
* Copyright (c) 2026 Arun Jose and OpenDash contributors, MIT license (full text in
  [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md))

According to the comments in that project's source, the protocol knowledge was itself derived by
those projects from the BikeConnect / KTM apps. This repository has no affiliation with those apps
either.

Golden test vectors in `Tests/BccuKitTests/Fixtures` are produced by running the original Kotlin
crypto and protocol code unmodified (apart from a deterministic random source), so the Swift port can
be checked byte for byte.

## This project

EasyTurn is MIT licensed, Copyright (c) 2026 the EasyTurn authors. See [LICENSE](LICENSE).
