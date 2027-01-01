#import <Foundation/Foundation.h>

BOOL GVMVietMapIsHeadlessBackground(void);
BOOL GVMVietMapBGFilterMapboxGPSEnabled(void);
BOOL GVMVietMapBGFastExitOnTerminateEnabled(void);
void GVMVietMapRefreshBackgroundRender(void);
void GVMVietMapRegisterExitCleanupHandler(void (*handler)(void));
