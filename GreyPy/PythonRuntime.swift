import Foundation

struct PythonRunResult {
    let output: String
    let succeeded: Bool
}

final class PythonRuntime {
    static let shared = PythonRuntime()

    private let queue = DispatchQueue(label: "dev.grey.greypy.python", qos: .userInitiated)
    private var initialized = false

    private init() {}

    func run(source: String, fileName: String, onOutput: @escaping (String) -> Void, completion: @escaping (PythonRunResult) -> Void) {
        // Clear a stale stop marker before queuing this run. Do not clear it
        // again during execute(): the user may press Stop while CPython starts.
        try? FileManager.default.removeItem(at: stopURL)
        queue.async {
            do {
                try self.initializeIfNeeded()
                let result = try self.execute(source: source, fileName: fileName, onOutput: onOutput)
                DispatchQueue.main.async { completion(result) }
            } catch {
                let diagnostic = self.previousDiagnostic ?? "No runtime diagnostic log was created."
                DispatchQueue.main.async {
                    completion(PythonRunResult(
                        output: "Python runtime error: \(error.localizedDescription)\n\nRuntime diagnostics:\n\(diagnostic)",
                        succeeded: false
                    ))
                }
            }
        }
    }

    // The marker is written from the UI thread; the Python trace hook checks it periodically.
    func stop() {
        try? Data("stop".utf8).write(to: stopURL, options: .atomic)
    }

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var stopURL: URL {
        documentsURL.appendingPathComponent(".greypy-stop")
    }

    private var diagnosticURL: URL {
        documentsURL.appendingPathComponent(".greypy-runtime.log")
    }

    private var inputURL: URL {
        documentsURL.appendingPathComponent(".greypy-input.txt")
    }

    func sendInput(_ value: String) {
        guard let data = (value + "\n").data(using: .utf8) else { return }
        let url = inputURL
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: data)
            return
        }
        do {
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } catch {
            // The console remains usable; a later input can retry.
        }
    }

    private func recordStage(_ stage: String) {
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(stage)\n"
        if let data = line.data(using: .utf8) {
            if let handle = try? FileHandle(forWritingTo: diagnosticURL) {
                defer { try? handle.close() }
                try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: diagnosticURL, options: .atomic)
            }
        }
    }

    var previousDiagnostic: String? {
        guard let value = try? String(contentsOf: diagnosticURL, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    private func initializeIfNeeded() throws {
        guard !initialized else {
            recordStage("Python runtime already initialized")
            return
        }

        try? FileManager.default.removeItem(at: diagnosticURL)
        recordStage("Initializing CPython")

        guard let pythonHome = Bundle.main.resourceURL?.appendingPathComponent("python", isDirectory: true),
              FileManager.default.fileExists(atPath: pythonHome.appendingPathComponent("lib").path) else {
            throw RuntimeError.missingRuntime
        }

        recordStage("Python home: \(pythonHome.path)")
        setenv("PYTHONHOME", pythonHome.path, 1)

        // Use the CA bundle shipped inside the app; iOS containers do not
        // provide the conventional /etc/ssl/cert.pem path used by OpenSSL.
        guard let caBundleURL = Bundle.main.resourceURL?
            .appendingPathComponent("certifi", isDirectory: true)
            .appendingPathComponent("cacert.pem"),
              FileManager.default.fileExists(atPath: caBundleURL.path) else {
            let message = "Bundled CA certificate file is missing (certifi/cacert.pem)."
            recordStage(message)
            throw RuntimeError.initializationFailed(message)
        }

        setenv("SSL_CERT_FILE", caBundleURL.path, 1)
        setenv("REQUESTS_CA_BUNDLE", caBundleURL.path, 1)
        setenv("CURL_CA_BUNDLE", caBundleURL.path, 1)
        recordStage("SSL CA bundle: \(caBundleURL.path)")
        recordStage("SSL CA bundle bytes: \(((try? FileManager.default.attributesOfItem(atPath: caBundleURL.path)[.size]) as? NSNumber)?.intValue ?? -1)")

        let packagesURL = documentsURL.appendingPathComponent("site-packages", isDirectory: true)
        try FileManager.default.createDirectory(at: packagesURL, withIntermediateDirectories: true)

        let standardLibraryURL = pythonHome.appendingPathComponent("lib/python3.13", isDirectory: true)
        let dynamicModulesURL = standardLibraryURL.appendingPathComponent("lib-dynload", isDirectory: true)

        var searchPaths = [standardLibraryURL.path]
        if FileManager.default.fileExists(atPath: dynamicModulesURL.path) {
            searchPaths.append(dynamicModulesURL.path)
        }
        searchPaths.append(contentsOf: [packagesURL.path, documentsURL.path])

        let pythonPath = searchPaths.joined(separator: ":")
        setenv("PYTHONPATH", pythonPath, 1)
        setenv("PYTHONDONTWRITEBYTECODE", "1", 1)

        let encodingsURL = standardLibraryURL.appendingPathComponent("encodings/__init__.py")
        let codecsURL = standardLibraryURL.appendingPathComponent("codecs.py")
        recordStage("Runtime files: encodings=\(FileManager.default.fileExists(atPath: encodingsURL.path)) at \(encodingsURL.path), codecs=\(FileManager.default.fileExists(atPath: codecsURL.path)) at \(codecsURL.path), lib-dynload=\(FileManager.default.fileExists(atPath: dynamicModulesURL.path)) at \(dynamicModulesURL.path)")
        recordStage("Starting configured CPython initialization")

        if let initializationError = GreyPyInitializePython(pythonHome.path, pythonPath) {
            recordStage("CPython initialization error: \(initializationError)")
            throw RuntimeError.initializationFailed(initializationError)
        }

        guard Py_IsInitialized() != 0 else {
            let message = "Py_InitializeFromConfig returned, but Py_IsInitialized() is false"
            recordStage("Configured initialization returned without an initialized interpreter")
            throw RuntimeError.initializationFailed(message)
        }

        recordStage("CPython initialized successfully")

        // Py_Initialize leaves the GIL held by the initializing thread.
        // Release it so later serial-queue work can safely acquire it,
        // even if GCD schedules that work on a different worker thread.
        _ = PyEval_SaveThread()
        initialized = true
        recordStage("GIL released after initialization")
    }

    private func execute(source: String, fileName: String, onOutput: @escaping (String) -> Void) throws -> PythonRunResult {
        recordStage("Preparing script: \(fileName)")
        recordStage("User source UTF-8 bytes: \(source.utf8.count)")
        let outputURL = documentsURL.appendingPathComponent("greypy-output-\(UUID().uuidString).txt")
        FileManager.default.createFile(atPath: outputURL.path, contents: Data())

        // Keep one reader open for the entire run. Re-opening a FileHandle on
        // every polling tick creates needless filesystem work on iOS.
        let streamQueue = DispatchQueue(label: "dev.grey.greypy.output-stream", qos: .utility)
        let streamHandle = try? FileHandle(forReadingFrom: outputURL)
        var readOffset: UInt64 = 0
        let streamTimer = DispatchSource.makeTimerSource(queue: streamQueue)
        streamTimer.schedule(deadline: .now(), repeating: .milliseconds(250), leeway: .milliseconds(40))
        streamTimer.setEventHandler {
            guard let handle = streamHandle else { return }
            do {
                try handle.seek(toOffset: readOffset)
                let data = try handle.readToEnd() ?? Data()
                guard !data.isEmpty else { return }
                readOffset += UInt64(data.count)
                let chunk = String(decoding: data, as: UTF8.self)
                DispatchQueue.main.async { onOutput(chunk) }
            } catch {
                // A short-lived read race while Python is writing is harmless.
            }
        }
        streamTimer.resume()

        let source64 = Data(source.utf8).base64EncodedString()
        let fileName64 = Data(fileName.utf8).base64EncodedString()
        let output64 = Data(outputURL.path.utf8).base64EncodedString()
        let stop64 = Data(stopURL.path.utf8).base64EncodedString()
        let input64 = Data(inputURL.path.utf8).base64EncodedString()
        try? Data().write(to: inputURL, options: .atomic)
        let workDir64 = Data(documentsURL.path.utf8).base64EncodedString()

        let bootstrap = """
        import base64, os, sys, traceback, time, linecache
        _src = base64.b64decode('\(source64)').decode('utf-8')
        _name = base64.b64decode('\(fileName64)').decode('utf-8')
        _out_path = base64.b64decode('\(output64)').decode('utf-8')
        _stop_path = base64.b64decode('\(stop64)').decode('utf-8')
        _input_path = base64.b64decode('\(input64)').decode('utf-8')
        _work_dir = base64.b64decode('\(workDir64)').decode('utf-8')
        _out = open(_out_path, 'w', encoding='utf-8', buffering=1)
        _oldout, _olderr = sys.stdout, sys.stderr
        sys.stdout = sys.stderr = _out
        import builtins
        _greypy_input_offset = 0

        # Keep source text available to inspect, traceback, pdb/bdb and sys.settrace.
        # The exact filename used here is also passed to compile().
        _greypy_source_names = set()
        _greypy_dynamic_counter = 0

        def _greypy_register_source(filename, source):
            if isinstance(source, bytes):
                source = source.decode('utf-8', errors='replace')
            if not isinstance(source, str):
                return
            linecache.cache[filename] = (len(source), None, source.splitlines(True), filename)
            _greypy_source_names.add(filename)

        _greypy_register_source(_name, _src)
        _greypy_original_compile = builtins.compile
        _greypy_original_exec = builtins.exec
        _greypy_original_eval = builtins.eval

        def _greypy_compile(source, filename, mode, flags=0, dont_inherit=False, optimize=-1, **kwargs):
            _greypy_register_source(filename, source)
            return _greypy_original_compile(
                source, filename, mode, flags, dont_inherit, optimize, **kwargs
            )

        def _greypy_exec(source, globals=None, locals=None, /, *, closure=None):
            global _greypy_dynamic_counter
            if isinstance(source, (str, bytes)):
                _greypy_dynamic_counter += 1
                source_name = f"{_name}::<exec:{_greypy_dynamic_counter}>"
                source = _greypy_compile(source, source_name, 'exec')
            if closure is not None:
                return _greypy_original_exec(source, globals, locals, closure=closure)
            if globals is None and locals is None:
                return _greypy_original_exec(source)
            if locals is None:
                return _greypy_original_exec(source, globals)
            return _greypy_original_exec(source, globals, locals)

        def _greypy_eval(source, globals=None, locals=None, /):
            global _greypy_dynamic_counter
            if isinstance(source, (str, bytes)):
                _greypy_dynamic_counter += 1
                source_name = f"{_name}::<eval:{_greypy_dynamic_counter}>"
                source = _greypy_compile(source, source_name, 'eval')
            if globals is None and locals is None:
                return _greypy_original_eval(source)
            if locals is None:
                return _greypy_original_eval(source, globals)
            return _greypy_original_eval(source, globals, locals)

        builtins.compile = _greypy_compile
        builtins.exec = _greypy_exec
        builtins.eval = _greypy_eval

        def _greypy_input(prompt=''):
            global _greypy_input_offset
            if prompt:
                _out.write(str(prompt))
                _out.flush()
            while True:
                try:
                    with open(_input_path, 'r', encoding='utf-8') as _input_file:
                        _input_file.seek(_greypy_input_offset)
                        _line = _input_file.readline()
                        if _line:
                            _greypy_input_offset = _input_file.tell()
                            return _line.rstrip('\\r\\n')
                except FileNotFoundError:
                    pass
                if os.path.exists(_stop_path):
                    raise KeyboardInterrupt('Execution stopped from GreyPy')
                time.sleep(0.08)

        builtins.input = _greypy_input
        _greypy_stop_message = 'Execution stopped from GreyPy'
        _greypy_line_counter = 0
        _greypy_next_check = 0.0

        def _greypy_trace(frame, event, arg):
            global _greypy_line_counter, _greypy_next_check
            _frame_name = frame.f_code.co_filename
            if _frame_name not in _greypy_source_names:
                # Also register user-owned .py modules imported from the project
                # directory. Standard-library/site-packages tracing stays disabled.
                if _frame_name.startswith(_work_dir + os.sep) and _frame_name.endswith('.py'):
                    try:
                        with open(_frame_name, 'r', encoding='utf-8') as _source_file:
                            _greypy_register_source(_frame_name, _source_file.read())
                    except (OSError, UnicodeError):
                        return None
                else:
                    return None
            if event == 'line':
                _greypy_line_counter += 1
                if _greypy_line_counter >= 128:
                    _greypy_line_counter = 0
                    now = time.monotonic()
                    if now >= _greypy_next_check:
                        _greypy_next_check = now + 0.20
                        if os.path.exists(_stop_path):
                            raise KeyboardInterrupt(_greypy_stop_message)
            return _greypy_trace

        _greypy_exit_code = 0
        try:
            os.chdir(_work_dir)
            sys.settrace(_greypy_trace)
            _greypy_original_exec(_greypy_compile(_src, _name, 'exec'), {'__name__': '__main__', '__file__': _name})
        except SystemExit as exc:
            _code = exc.code
            _greypy_exit_code = _code if isinstance(_code, int) else (0 if _code is None else 1)
            _out.write(f'\\nProcess finished with exit code {_greypy_exit_code}\\n')
        except KeyboardInterrupt as exc:
            if str(exc) == _greypy_stop_message:
                _out.write('\\n[GreyPy] Execution stopped by user.\\n')
            else:
                traceback.print_exc(file=_out)
        except OSError as exc:
            _message = str(exc).lower()
            if 'process' in _message or 'not supported' in _message or getattr(exc, 'errno', None) in (38, 45, 95):
                _out.write('\\n[GreyPy] subprocess is unavailable on iOS in this Python environment. Use threading or asyncio tasks instead.\\n')
            else:
                traceback.print_exc(file=_out)
        except BaseException:
            traceback.print_exc(file=_out)
        finally:
            sys.settrace(None)
            builtins.compile = _greypy_original_compile
            builtins.exec = _greypy_original_exec
            builtins.eval = _greypy_original_eval
            # Keep source cached until traceback/inspect output has been produced,
            # then remove every entry registered by this run.
            for _cached_name in _greypy_source_names:
                linecache.cache.pop(_cached_name, None)
            sys.stdout, sys.stderr = _oldout, _olderr
            _out.flush()
            _out.close()
            try:
                os.remove(_stop_path)
            except OSError:
                pass
        """

        recordStage("Acquiring GIL for script")
        let gil = PyGILState_Ensure()
        recordStage("GIL acquired; entering Python bootstrap")
        let pythonError = GreyPyRunString(bootstrap)
        let status = pythonError == nil ? 0 : -1
        recordStage("Python bootstrap returned status \(status)")
        if let pythonError {
            recordStage("Python bootstrap exception: \(pythonError)")
        }
        PyGILState_Release(gil)
        recordStage("GIL released after script")

        streamTimer.cancel()
        let finalChunk = streamQueue.sync { () -> String in
            guard let handle = streamHandle else { return "" }
            defer { try? handle.close() }
            do {
                try handle.seek(toOffset: readOffset)
                let data = try handle.readToEnd() ?? Data()
                readOffset += UInt64(data.count)
                return String(decoding: data, as: UTF8.self)
            } catch {
                return ""
            }
        }

        if !finalChunk.isEmpty {
            DispatchQueue.main.async { onOutput(finalChunk) }
        }

        let outputExists = FileManager.default.fileExists(atPath: outputURL.path)
        let outputSize = ((try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size]) as? NSNumber)?.intValue ?? 0
        let outputTail: String = {
            guard let handle = try? FileHandle(forReadingFrom: outputURL) else { return "" }
            defer { try? handle.close() }
            let tailByteLimit: UInt64 = 400_000
            let startOffset = outputSize > Int(tailByteLimit) ? UInt64(outputSize) - tailByteLimit : 0
            do {
                try handle.seek(toOffset: startOffset)
                let data = try handle.readToEnd() ?? Data()
                return String(String(decoding: data, as: UTF8.self).suffix(100_000))
            } catch {
                return ""
            }
        }()
        let output = outputTail
        recordStage("Output file exists: \(outputExists), bytes: \(outputSize), PyRun status: \(status)")
        try? FileManager.default.removeItem(at: outputURL)

        let wasStopped = output.contains("[GreyPy] Execution stopped by user.")
        // A script that completes without printing is still a successful run.
        // Empty stdout is not an execution error.
        let hasNonzeroExitCode = output.range(
            of: #"Process finished with exit code -?[1-9]\\d*"#,
            options: .regularExpression
        ) != nil
        let succeeded = status == 0
            && !hasNonzeroExitCode
            && !output.contains("Traceback (most recent call last):")
            && !wasStopped

        if wasStopped {
            recordStage("Script stopped by user")
        } else {
            recordStage(succeeded ? "Script completed successfully" : "Script completed with errors or empty output")
        }

        if output.isEmpty {
            return PythonRunResult(
                output: succeeded ? "Script completed without output.\n" : "Python finished without captured output. Check runtime diagnostics.\n",
                succeeded: succeeded
            )
        }

        return PythonRunResult(output: output, succeeded: succeeded)
    }

    private enum RuntimeError: LocalizedError {
        case missingRuntime
        case initializationFailed(String)

        var errorDescription: String? {
            switch self {
            case .missingRuntime:
                return "Embedded CPython files are missing from the app bundle."
            case .initializationFailed(let message):
                return "CPython initialization failed: \(message)"
            }
        }
    }
}
