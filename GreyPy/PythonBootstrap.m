#import <Foundation/Foundation.h>
#include <Python.h>

// Returns nil when CPython initializes successfully; otherwise returns a readable error.
NSString * _Nullable GreyPyInitializePython(void) {
    PyPreConfig preconfig;
    PyPreConfig_InitPythonConfig(&preconfig);
    preconfig.utf8_mode = 1;

    PyStatus status = Py_PreInitialize(&preconfig);
    if (PyStatus_Exception(status)) {
        NSString *message = status.err_msg
            ? [NSString stringWithUTF8String:status.err_msg]
            : @"Py_PreInitialize failed without an error message";
        PyPreConfig_Clear(&preconfig);
        return message;
    }
    PyPreConfig_Clear(&preconfig);

    PyConfig config;
    PyConfig_InitPythonConfig(&config);
    config.buffered_stdio = 0;
    config.write_bytecode = 0;
    config.install_signal_handlers = 1;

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
