#include <Geode/DefaultInclude.hpp>

#include <Geode/loader/Dirs.hpp>
#include <Geode/Utils.hpp>
#include "../load.hpp"
#include "../../loader/LoaderImpl.hpp"
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <unistd.h>

#include <thread>

using namespace geode::prelude;

#ifdef GEODE_IS_IOS
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

namespace {
using SetCategoryFn = BOOL (*)(id, SEL, AVAudioSessionCategory, NSError**);
using SetCategoryWithOptionsFn = BOOL (*)(id, SEL, AVAudioSessionCategory, AVAudioSessionCategoryOptions, NSError**);
using SetCategoryWithModeOptionsFn = BOOL (*)(id, SEL, AVAudioSessionCategory, AVAudioSessionMode,
                                              AVAudioSessionCategoryOptions, NSError**);

SetCategoryFn s_setCategory = nullptr;
SetCategoryWithOptionsFn s_setCategoryWithOptions = nullptr;
SetCategoryWithModeOptionsFn s_setCategoryWithModeOptions = nullptr;

bool isSilentSwitchCategory(AVAudioSessionCategory category) {
    return [category isEqualToString:AVAudioSessionCategoryAmbient] ||
           [category isEqualToString:AVAudioSessionCategorySoloAmbient];
}

BOOL geodeSetCategory(id self, SEL selector, AVAudioSessionCategory category, NSError** error) {
    if (isSilentSwitchCategory(category)) {
        NSLog(@"[Geode] Overriding %@ audio session with AVAudioSessionCategoryPlayback", category);
        category = AVAudioSessionCategoryPlayback;
    }
    return s_setCategory(self, selector, category, error);
}

BOOL geodeSetCategoryWithOptions(id self, SEL selector, AVAudioSessionCategory category,
                                 AVAudioSessionCategoryOptions options, NSError** error) {
    if (isSilentSwitchCategory(category)) {
        NSLog(@"[Geode] Overriding %@ audio session with AVAudioSessionCategoryPlayback", category);
        category = AVAudioSessionCategoryPlayback;
        options |= AVAudioSessionCategoryOptionMixWithOthers;
    }
    return s_setCategoryWithOptions(self, selector, category, options, error);
}

BOOL geodeSetCategoryWithModeOptions(id self, SEL selector, AVAudioSessionCategory category, AVAudioSessionMode mode,
                                     AVAudioSessionCategoryOptions options, NSError** error) {
    if (isSilentSwitchCategory(category)) {
        NSLog(@"[Geode] Overriding %@ audio session with AVAudioSessionCategoryPlayback", category);
        category = AVAudioSessionCategoryPlayback;
        options |= AVAudioSessionCategoryOptionMixWithOthers;
    }
    return s_setCategoryWithModeOptions(self, selector, category, mode, options, error);
}

void installIOSPlaybackAudioSessionFix() {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class audioSessionClass = [AVAudioSession class];

        Method setCategory = class_getInstanceMethod(audioSessionClass, @selector(setCategory:error:));
        if (setCategory) {
            s_setCategory = reinterpret_cast<SetCategoryFn>(method_getImplementation(setCategory));
            method_setImplementation(setCategory, reinterpret_cast<IMP>(geodeSetCategory));
        }

        Method setCategoryWithOptions = class_getInstanceMethod(
            audioSessionClass, @selector(setCategory:withOptions:error:));
        if (setCategoryWithOptions) {
            s_setCategoryWithOptions = reinterpret_cast<SetCategoryWithOptionsFn>(
                method_getImplementation(setCategoryWithOptions));
            method_setImplementation(setCategoryWithOptions, reinterpret_cast<IMP>(geodeSetCategoryWithOptions));
        }

        Method setCategoryWithModeOptions = class_getInstanceMethod(
            audioSessionClass, @selector(setCategory:mode:options:error:));
        if (setCategoryWithModeOptions) {
            s_setCategoryWithModeOptions = reinterpret_cast<SetCategoryWithModeOptionsFn>(
                method_getImplementation(setCategoryWithModeOptions));
            method_setImplementation(setCategoryWithModeOptions,
                                     reinterpret_cast<IMP>(geodeSetCategoryWithModeOptions));
        }

        NSError* error = nil;
        if (![[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback
                                              withOptions:AVAudioSessionCategoryOptionMixWithOthers
                                                    error:&error]) {
            NSLog(@"[Geode] Failed to set Playback audio session: %@", error);
        }
    });
}
} // namespace
#endif

// static bool(*s_applicationDidFinishLaunchingOrig)(void*, SEL, void*, void*);

// bool applicationDidFinishLaunchingHook(void* self, SEL sel, void* p1, void* p2) {
//     // updateGeode();

    
    
//     return s_applicationDidFinishLaunchingOrig(self, sel, p1, p2);
// }


// bool loadGeode() {
//     auto orig = geode::hook::replaceObjcMethod("AppController", "application:didFinishLaunchingWithOptions:", (void*)applicationDidFinishLaunchingHook);
//     if (!orig)
//         return false;

//     s_applicationDidFinishLaunchingOrig = reinterpret_cast<bool(*)(void*, SEL, void*, void*)>(orig.unwrap());
//     return true;
// }

__attribute__((constructor)) void _entry() {
    int exitCode = geodeEntry(nullptr);
    if (exitCode != 0) return;

#ifdef GEODE_IS_IOS
    installIOSPlaybackAudioSessionFix();
#endif

#if defined(GEODE_IS_IOS) && GEODE_COMP_GD_VERSION != 22091
    #error "Unsupported version for iOS clipping node fix, please update the addresses"
#endif

    auto mod = LoaderImpl::get()->getInternalMod();
    // Patches the depth format of gd to be GL_DEPTH24_STENCIL8_OES, fixing the CCClippingNode recreation
    if (Loader::get()->isPatchless()) {
        GEODE_MOD_STATIC_PATCH(0x307738, "\x03\x1e\x91\x52");
    }
    else {
        auto const address = reinterpret_cast<void*>(geode::base::get() + 0x307738);
        (void) mod->patch(address, { 0x03, 0x1e, 0x91, 0x52 });
    }
}
