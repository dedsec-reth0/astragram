// AstraGram: runs plugins on QuickJS. Texts cross as UTF-8 bytes, since JNI's own strings mangle emoji.
#include <jni.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "quickjs/quickjs.h"

typedef struct {
    JSRuntime *runtime;
    JSContext *context;
    JNIEnv *env;
    jobject host;
    jmethodID call;
    int64_t deadline;
} Plugin;

static int64_t now(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return (int64_t) time.tv_sec * 1000 + time.tv_nsec / 1000000;
}

static int interrupted(JSRuntime *runtime, void *opaque) {
    (void) runtime;
    return now() > ((Plugin *) opaque)->deadline;
}

static jbyteArray bytes(JNIEnv *env, const char *text, size_t length) {
    jbyteArray result = (*env)->NewByteArray(env, (jsize) length);
    if (result) {
        (*env)->SetByteArrayRegion(env, result, 0, (jsize) length, (const jbyte *) text);
    }
    return result;
}

static jbyteArray argument(JSContext *context, JNIEnv *env, int argc, JSValueConst *argv, int index) {
    if (index >= argc || !JS_IsString(argv[index])) {
        return NULL;
    }
    size_t length = 0;
    const char *text = JS_ToCStringLen(context, &length, argv[index]);
    if (!text) {
        return NULL;
    }
    jbyteArray result = bytes(env, text, length);
    JS_FreeCString(context, text);
    return result;
}

static JSValue host(JSContext *context, JSValueConst self, int argc, JSValueConst *argv, int function) {
    (void) self;
    Plugin *plugin = JS_GetContextOpaque(context);
    JNIEnv *env = plugin->env;
    jbyteArray first = argument(context, env, argc, argv, 0);
    jbyteArray second = argument(context, env, argc, argv, 1);
    jbyteArray answer = (*env)->CallObjectMethod(env, plugin->host, plugin->call, function, first, second);
    JSValue result = JS_NULL;
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
    } else if (answer) {
        jsize length = (*env)->GetArrayLength(env, answer);
        jbyte *data = (*env)->GetByteArrayElements(env, answer, NULL);
        if (data) {
            result = JS_NewStringLen(context, (const char *) data, (size_t) length);
            (*env)->ReleaseByteArrayElements(env, answer, data, JNI_ABORT);
        }
        (*env)->DeleteLocalRef(env, answer);
    }
    if (first) {
        (*env)->DeleteLocalRef(env, first);
    }
    if (second) {
        (*env)->DeleteLocalRef(env, second);
    }
    return result;
}

JNIEXPORT jlong JNICALL Java_org_astragram_AstraJS_nativeCreate(JNIEnv *env, jobject self) {
    Plugin *plugin = calloc(1, sizeof(Plugin));
    if (!plugin) {
        return 0;
    }
    plugin->runtime = JS_NewRuntime();
    plugin->context = plugin->runtime ? JS_NewContext(plugin->runtime) : NULL;
    if (!plugin->context) {
        if (plugin->runtime) {
            JS_FreeRuntime(plugin->runtime);
        }
        free(plugin);
        return 0;
    }
    JS_SetMemoryLimit(plugin->runtime, 32 * 1024 * 1024);
    JS_SetMaxStackSize(plugin->runtime, 256 * 1024);
    JS_SetInterruptHandler(plugin->runtime, interrupted, plugin);
    JS_SetContextOpaque(plugin->context, plugin);
    plugin->host = (*env)->NewGlobalRef(env, self);
    plugin->call = (*env)->GetMethodID(env, (*env)->GetObjectClass(env, self), "onHost", "(I[B[B)[B");
    static const char *names[] = {"__astraLog", "__astraNotify", "__astraStorageGet", "__astraStorageSet"};
    JSValue global = JS_GetGlobalObject(plugin->context);
    for (int i = 0; i < 4; i++) {
        JS_SetPropertyStr(plugin->context, global, names[i], JS_NewCFunctionMagic(plugin->context, host, names[i], i == 3 ? 2 : 1, JS_CFUNC_generic_magic, i));
    }
    JS_FreeValue(plugin->context, global);
    return (jlong) (intptr_t) plugin;
}

// One letter for the kind of the value, then its text: s string, n null, u undefined, b1/b0 boolean, o anything else,
// e an error (the plugin threw, or ran past its time).
JNIEXPORT jbyteArray JNICALL Java_org_astragram_AstraJS_nativeEval(JNIEnv *env, jobject self, jlong pointer, jbyteArray code, jint limit) {
    (void) self;
    Plugin *plugin = (Plugin *) (intptr_t) pointer;
    JSContext *context = plugin->context;
    jsize length = (*env)->GetArrayLength(env, code);
    char *source = malloc((size_t) length + 1);
    if (!source) {
        return NULL;
    }
    (*env)->GetByteArrayRegion(env, code, 0, length, (jbyte *) source);
    source[length] = 0;
    plugin->env = env;
    plugin->deadline = now() + limit;
    // Calls may come from different threads: the stack is measured from this one.
    JS_UpdateStackTop(plugin->runtime);
    JSValue value = JS_Eval(context, source, (size_t) length, "plugin.js", JS_EVAL_TYPE_GLOBAL);
    free(source);
    char kind = 'o';
    JSValue shown = JS_UNDEFINED;
    if (JS_IsException(value)) {
        kind = 'e';
        JSValue error = JS_GetException(context);
        if (JS_IsString(error)) {
            shown = JS_DupValue(context, error);
        } else if (JS_IsObject(error)) {
            // The message only when it is a plain string: its getters and toString are the plugin's code.
            JSPropertyDescriptor property;
            JSAtom atom = JS_NewAtom(context, "message");
            if (JS_GetOwnProperty(context, &property, error, atom) > 0) {
                if (JS_IsString(property.value)) {
                    shown = JS_DupValue(context, property.value);
                }
                JS_FreeValue(context, property.value);
                JS_FreeValue(context, property.getter);
                JS_FreeValue(context, property.setter);
            }
            JS_FreeAtom(context, atom);
        }
        JS_FreeValue(context, error);
    } else if (JS_IsString(value)) {
        kind = 's';
        shown = JS_DupValue(context, value);
    } else if (JS_IsNull(value)) {
        kind = 'n';
    } else if (JS_IsUndefined(value)) {
        kind = 'u';
    }
    size_t textLength = 0;
    const char *text = JS_IsString(shown) ? JS_ToCStringLen(context, &textLength, shown) : NULL;
    char *answer = malloc(textLength + 2);
    jbyteArray result = NULL;
    if (answer) {
        answer[0] = kind;
        size_t total = 1;
        if (JS_IsBool(value)) {
            answer[0] = 'b';
            answer[1] = JS_ToBool(context, value) ? '1' : '0';
            total = 2;
        } else if (text) {
            memcpy(answer + 1, text, textLength);
            total += textLength;
        }
        result = bytes(env, answer, total);
        free(answer);
    }
    if (text) {
        JS_FreeCString(context, text);
    }
    JS_FreeValue(context, shown);
    JS_FreeValue(context, value);
    plugin->env = NULL;
    return result;
}

JNIEXPORT void JNICALL Java_org_astragram_AstraJS_nativeFree(JNIEnv *env, jobject self, jlong pointer) {
    (void) self;
    Plugin *plugin = (Plugin *) (intptr_t) pointer;
    plugin->env = env;
    JS_FreeContext(plugin->context);
    JS_FreeRuntime(plugin->runtime);
    (*env)->DeleteGlobalRef(env, plugin->host);
    free(plugin);
}
