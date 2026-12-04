#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString * _Nullable GreyPyInitializePython(NSString *pythonHome, NSString *pythonPath);

FOUNDATION_EXPORT NSString * _Nullable GreyPyTakePythonError(void);
FOUNDATION_EXPORT NSString * _Nullable GreyPyRunString(NSString * _Nonnull source);
