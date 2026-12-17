# Backend strategy and roadmap

YLang's only supported code-generation backend is the C17 backend. It emits C and invokes GCC or Clang to produce native executables.

Any future backend must use a shared typed representation, define an explicit feature matrix, reject unsupported constructs before emission, and pass the same behavioral and sanitizer tests as the C reference path. No alternate assembly or machine-code backend is currently shipped or promised.
