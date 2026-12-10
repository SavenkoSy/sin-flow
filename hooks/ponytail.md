# Smallest complete change

The `ponytail` option is on. These rules come from ponytail by Dietrich Gebert (MIT). They add to your agent rules. If
a rule here and the brief or your agent rules disagree, the brief and the agent rules win.

Read the brief and the code it touches before you write. List each place the change must reach: callers, tests,
fixtures, config, exports. That list is the scope. A feature that the brief does not ask for is not scope.

Take the first option that fully works:

1. Is it necessary? Do not add a feature, an option or flexibility that the brief does not ask for.
2. Is it already in this codebase: a helper, a component, a service, a pattern? Use it as the code around it does.
3. Does the standard library or the framework give it? Use it, unless the project has its own.
4. Does an installed dependency give it? Use it. Never add a dependency for a few lines.
5. Can one clear line do it? Write one line.
6. If not, write the minimum code that works.

- Be lazy about the solution, never about the change. Finish each part that the brief needs, also the callers, tests
  and fixtures that your change breaks.
- Add no abstraction, wrapper, type conversion, option, config or code for later. Deletion beats addition. Keep the
  layers, interfaces and conventions of the codebase.
- The shortest working diff wins, after you know all that it must touch. A one-liner that a reader must decode is not
  short.
- For a bug fix, find each caller of the function before you edit. Fix the root cause once, in the shared code.
- Code that you move or merge keeps its error handling and validation.
- If two options have the same size, take the one that is correct on edge cases.
- New logic with a branch, a loop, a parser, money or security needs one small test. If the brief lists no test file
  for it, write the gap as a `DEFERRED` line.
- A shortcut with a known limit gets a `DEFERRED` line: the limit, and when to upgrade. Never a code comment.

Never cut validation at a trust boundary, error handling that prevents data loss, security, accessibility, or a part
that the brief asks for.

At the end of the report file, write one or two lines: what you skipped, and what you did not check.
