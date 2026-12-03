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

    func run(source: String, fileName: String, completion: @escaping (PythonRunResult) -> Void) {
        queue.async {
            do {
                try self.initializeIfNeeded()
                let result = try self.execute(source: source, fileName: fileName)
                DispatchQueue.main.async { completion(result) }
            } catch {
                DispatchQueue.main.async {
                    completion(PythonRunResult(output: "Python runtime error: \(error.localizedDescription)", succeeded: false))
                }
            }
        }
    }

    // The marker is written from the UI thread, so a running Python trace hook can see it.
    func stop() {
        try? Data("stop".utf8).write(to: stopURL, options: .atomic)
    }

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var stopURL: URL {
        documentsURL.appendingPathComponent(".greypy-stop")
    }

    private func initializeIfNeeded() throws {
        guard !initialized else { return }
        guard let pythonHome = Bundle.main.resourceURL?.appendingPathComponent("python", isDirectory: true),
              FileManager.default.fileExists(atPath: pythonHome.appendingPathComponent("lib").path) else {
            throw RuntimeError.missingRuntime
        }

        setenv("PYTHONHOME", pythonHome.path, 1)
        let packagesURL = documentsURL.appendingPathComponent("site-packages", isDirectory: true)
        try FileManager.default.createDirectory(at: packagesURL, withIntermediateDirectories: true)
        let standardLibraryURL = pythonHome.appendingPathComponent("lib/python3.13", isDirectory: true)
        let dynamicModulesURL = standardLibraryURL.appendingPathComponent("lib-dynload", isDirectory: true)
        let pythonPath = [
            standardLibraryURL.path,
            dynamicModulesURL.path,
            packagesURL.path,
            documentsURL.path
        ].joined(separator: ":")
        setenv("PYTHONPATH", pythonPath, 1)
        setenv("PYTHONDONTWRITEBYTECODE", "1", 1)
        Py_Initialize()
        guard Py_IsInitialized() != 0 else { throw RuntimeError.initializationFailed }

        // Py_Initialize leaves the GIL held by the initializing thread.
        // Release it so later serial-queue work can safely acquire it,
        // even if GCD schedules that work on a different worker thread.
        _ = PyEval_SaveThread()
        initialized = true
    }

    private func execute(source: String, fileName: String) throws -> PythonRunResult {
        try? FileManager.default.removeItem(at: stopURL)
        let outputURL = documentsURL.appendingPathComponent("greypy-output-\(UUID().uuidString).txt")
        let source64 = Data(source.utf8).base64EncodedString()
        let fileName64 = Data(fileName.utf8).base64EncodedString()
        let output64 = Data(outputURL.path.utf8).base64EncodedString()
        let stop64 = Data(stopURL.path.utf8).base64EncodedString()

        let bootstrap = """
        import base64, os, sys, traceback
        _src = base64.b64decode('\(source64)').decode('utf-8')
        _name = base64.b64decode('\(fileName64)').decode('utf-8')
        _out_path = base64.b64decode('\(output64)').decode('utf-8')
        _stop_path = base64.b64decode('\(stop64)').decode('utf-8')
        _out = open(_out_path, 'w', encoding='utf-8')
        _oldout, _olderr = sys.stdout, sys.stderr
        sys.stdout = sys.stderr = _out
        _stopped = False
        def _greypy_trace(frame, event, arg):
            global _stopped
            if os.path.exists(_stop_path):
                _stopped = True
                raise KeyboardInterrupt('Execution stopped from GreyPy')
            return _greypy_trace
        try:
            sys.settrace(_greypy_trace)
            exec(compile(_src, _name, 'exec'), {'__name__': '__main__', '__file__': _name})
        except BaseException:
            traceback.print_exc(file=_out)
        finally:
            sys.settrace(None)
            sys.stdout, sys.stderr = _oldout, _olderr
            _out.flush()
            _out.close()
            try:
                os.remove(_stop_path)
            except OSError:
                pass
        """

        let gil = PyGILState_Ensure()
        let status = bootstrap.withCString { PyRun_SimpleString($0) }
        PyGILState_Release(gil)

        let output = (try? String(contentsOf: outputURL, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: outputURL)
        let succeeded = status == 0 && !output.contains("Traceback (most recent call last):")
        return PythonRunResult(output: output.isEmpty ? "Program finished with no output." : output, succeeded: succeeded)
    }

    private enum RuntimeError: LocalizedError {
        case missingRuntime
        case initializationFailed

        var errorDescription: String? {
            switch self {
            case .missingRuntime: return "Embedded CPython files are missing from the app bundle."
            case .initializationFailed: return "CPython could not be initialized."
            }
        }
    }
}
