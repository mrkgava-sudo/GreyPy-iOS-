"""Regression tests for GreyPy's in-memory Python source registration.

Run with: python3 -m unittest tests/test_runner_linecache.py
These tests use only the Python standard library and mirror the runner's
linecache/compile/exec/eval behavior.
"""
import builtins
import inspect
import linecache
import traceback
import unittest


class RunnerSourceCacheTests(unittest.TestCase):
    def setUp(self):
        self.cached_names = set()
        self.original_compile = builtins.compile
        self.original_exec = builtins.exec
        self.original_eval = builtins.eval
        self.dynamic_counter = 0

        def register(filename, source):
            if isinstance(source, bytes):
                source = source.decode("utf-8", errors="replace")
            if not isinstance(source, str):
                return
            linecache.cache[filename] = (
                len(source), None, source.splitlines(True), filename
            )
            self.cached_names.add(filename)

        self.register = register

        def compile_source(source, filename, mode, flags=0,
                           dont_inherit=False, optimize=-1, **kwargs):
            register(filename, source)
            return self.original_compile(
                source, filename, mode, flags, dont_inherit, optimize, **kwargs
            )

        def exec_source(source, globals=None, locals=None, /, *, closure=None):
            if isinstance(source, (str, bytes)):
                self.dynamic_counter += 1
                source = compile_source(
                    source, f"<test>::exec:{self.dynamic_counter}", "exec"
                )
            if closure is not None:
                return self.original_exec(source, globals, locals, closure=closure)
            if globals is None and locals is None:
                return self.original_exec(source)
            if locals is None:
                return self.original_exec(source, globals)
            return self.original_exec(source, globals, locals)

        def eval_source(source, globals=None, locals=None, /):
            if isinstance(source, (str, bytes)):
                self.dynamic_counter += 1
                source = compile_source(
                    source, f"<test>::eval:{self.dynamic_counter}", "eval"
                )
            if globals is None and locals is None:
                return self.original_eval(source)
            if locals is None:
                return self.original_eval(source, globals)
            return self.original_eval(source, globals, locals)

        self.compile_source = compile_source
        self.exec_source = exec_source
        self.eval_source = eval_source

    def tearDown(self):
        for name in self.cached_names:
            linecache.cache.pop(name, None)

    def test_inspect_getsource_returns_in_memory_function_source(self):
        source = "def sample_function():\n    return 'source-visible'\n"
        filename = "<greyPy-test-main.py>"
        self.register(filename, source)
        namespace = {"__name__": "__main__", "__file__": filename}
        code = self.compile_source(source, filename, "exec")
        self.original_exec(code, namespace)

        self.assertIn("return 'source-visible'", inspect.getsource(
            namespace["sample_function"]
        ))

    def test_traceback_format_exc_includes_source_line(self):
        source = "def explode():\n    raise ValueError('boom')\n\nexplode()\n"
        filename = "<greyPy-test-traceback.py>"
        self.register(filename, source)
        try:
            self.original_exec(
                self.compile_source(source, filename, "exec"),
                {"__name__": "__main__", "__file__": filename},
            )
        except ValueError:
            rendered = traceback.format_exc()
        else:
            self.fail("ValueError was not raised")

        self.assertIn("raise ValueError('boom')", rendered)
        self.assertIn("ValueError: boom", rendered)

    def test_exec_and_eval_strings_are_registered(self):
        namespace = {}
        self.exec_source("def dynamic():\n    return 42\n", namespace)
        self.assertIn("return 42", inspect.getsource(namespace["dynamic"]))
        self.assertEqual(self.eval_source("6 * 7"), 42)


if __name__ == "__main__":
    unittest.main()
