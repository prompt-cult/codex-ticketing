# Repository rules

## Tooling language

Non-trivial build, release, test, and deployment tooling must be written in
[Teal](https://gist.github.com/simbo1905/2e2597574d0204e5b2ebed33c2095ecc)
(`.tl`) under `tooling/`, following the `teal-build-tooling` skill, the LuaJIT
5.1 ABI and `tl.loader` bootstrap. Shell scripts are thin glue only; do not add
Python for tooling.
