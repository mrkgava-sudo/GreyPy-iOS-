#import <Foundation/Foundation.h>
#include <Python.h>
#include <stdlib.h>
#include <string.h>

// Initialize CPython with explicit paths inside the app bundle.
// Relying on automatic path discovery is fragile for embedded iOS runtimes.
NSString * _Nullable GreyPyInitializePython(NSString *pythonHome, NSString *pythonPath) {
    PyPreConfig preconfig;
    PyPreConfig_InitPythonConfig(&preconfig);
    preconfig.utf8_mode = 1;

    PyStatus status = Py_PreInitialize(&preconfig);
    if (PyStatus_Exception(status)) {
        return status.err_msg
            ? [NSString stringWithUTF8String:status.err_msg]
            : @"Py_PreInitialize failed without an error message";
    }

    PyConfig config;
    PyConfig_InitPythonConfig(&config);
    config.buffered_stdio = 0;
    config.write_bytecode = 0;
    config.install_signal_handlers = 1;
    config.use_environment = 0;

    status = PyConfig_SetBytesString(&config, &config.home, pythonHome.UTF8String);
    if (PyStatus_Exception(status)) {
        NSString *message = status.err_msg
            ? [NSString stringWithUTF8String:status.err_msg]
            : @"Unable to set CPython home";
        PyConfig_Clear(&config);
        return message;
    }

    // Set sys.path explicitly so CPython never guesses paths from an iOS app executable.
    char *paths = strdup(pythonPath.UTF8String);
    if (paths == NULL) {
        PyConfig_Clear(&config);
        return @"Unable to allocate memory for CPython search paths";
    }

    char *savePointer = NULL;
    for (char *path = strtok_r(paths, ":", &savePointer);
         path != NULL;
         path = strtok_r(NULL, ":", &savePointer)) {
        wchar_t *widePath = Py_DecodeLocale(path, NULL);
        if (widePath == NULL) {
            free(paths);
            PyConfig_Clear(&config);
            return @"Unable to decode a CPython search path";
        }

        status = PyWideStringList_Append(&config.module_search_paths, widePath);
        PyMem_RawFree(widePath);
        if (PyStatus_Exception(status)) {
            NSString *message = status.err_msg
                ? [NSString stringWithUTF8String:status.err_msg]
                : @"Unable to append a CPython search path";
            free(paths);
            PyConfig_Clear(&config);
            return message;
        }
    }
    free(paths);
    config.module_search_paths_set = 1;

    status = Py_InitializeFromConfig(&config);
    if (PyStatus_Exception(status)) {
        NSString *message = status.err_msg
            ? [NSString stringWithUTF8String:status.err_msg]
            : @"Py_InitializeFromConfig failed without an error message";
        PyConfig_Clear(&config);
        return message;
    }

    PyConfig_Clear(&config);
    return nil;
}

// Capture the active CPython exception while the GIL is still held.
NSString * _Nullable GreyPyTakePythonError(void) {
    if (!PyErr_Occurred()) {
        return nil;
    }

    PyObject *type = NULL;
    PyObject *value = NULL;
    PyObject *traceback = NULL;
    PyErr_Fetch(&type, &value, &traceback);
    PyErr_NormalizeException(&type, &value, &traceback);

    PyObject *textObject = value ? PyObject_Str(value) : NULL;
    const char *utf8 = textObject ? PyUnicode_AsUTF8(textObject) : NULL;
    NSString *message = utf8
        ? [NSString stringWithUTF8String:utf8]
        : @"Unknown Python exception (unable to format exception)";

    Py_XDECREF(textObject);
    Py_XDECREF(type);
    Py_XDECREF(value);
    Py_XDECREF(traceback);
    return message;
}

// Execute Python source and preserve the exception for Swift diagnostics.
NSString * _Nullable GreyPyRunString(NSString * _Nonnull source) {
    PyObject *globals = PyDict_New();
    if (globals == NULL) {
        return GreyPyTakePythonError() ?: @"Unable to allocate Python globals";
    }

    if (PyDict_SetItemString(globals, "__builtins__", PyEval_GetBuiltins()) != 0) {
        Py_DECREF(globals);
        return GreyPyTakePythonError() ?: @"Unable to initialize Python builtins";
    }

    PyObject *result = PyRun_StringFlags(source.UTF8String, Py_file_input, globals, globals, NULL);
    Py_DECREF(globals);
    if (result == NULL) {
        return GreyPyTakePythonError() ?: @"Python execution failed without an exception message";
    }

    Py_DECREF(result);
    return nil;
}
