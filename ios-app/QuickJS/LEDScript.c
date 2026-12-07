#include "LEDScript.h"
#include "quickjs.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

struct LEDScript {
    JSRuntime *runtime;
    JSContext *context;
    LEDScriptLog log;
    void *info;
    double deadline;
};

static double now(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return (double)time.tv_sec + (double)time.tv_nsec / 1e9;
}

static int expired(JSContext *context, void *opaque) {
    (void)context;
    return now() > ((LEDScript *)opaque)->deadline;
}

static JSValue host_log(JSContext *context, JSValueConst this, int count, JSValueConst *arguments) {
    (void)this;
    LEDScript *script = JS_GetContextOpaque(context);
    const char *text = count > 0 ? JS_ToCString(context, arguments[0]) : NULL;
    if (count > 0 && !text) return JS_EXCEPTION;
    script->log(script->info, text ? text : "undefined");
    JS_FreeCString(context, text);
    return JS_UNDEFINED;
}

LEDScript *led_script_new(LEDScriptLog log, void *info) {
    LEDScript *script = calloc(1, sizeof *script);
    if (!script) return NULL;
    script->log = log;
    script->info = info;
    script->deadline = now() + 5;
    script->runtime = JS_NewRuntime();
    if (script->runtime) script->context = JS_NewContext(script->runtime);
    if (!script->context) {
        led_script_free(script);
        return NULL;
    }
    // La pile d'un thread secondaire ne fait que 512 Ko.
    JS_SetMaxStackSize(script->runtime, 192 * 1024);
    JS_SetMemoryLimit(script->runtime, 16 * 1024 * 1024);
    JS_SetInterruptHandler(script->runtime, expired, script);
    JS_SetContextOpaque(script->context, script);
    JSValue global = JS_GetGlobalObject(script->context), host = JS_NewObject(script->context);
    JS_SetPropertyStr(script->context, host, "log", JS_NewCFunction(script->context, host_log, "log", 1));
    JS_SetPropertyStr(script->context, global, "host", host);
    JS_FreeValue(script->context, global);
    return script;
}

void led_script_free(LEDScript *script) {
    if (!script) return;
    if (script->context) JS_FreeContext(script->context);
    if (script->runtime) JS_FreeRuntime(script->runtime);
    free(script);
}

/// Copie toujours valide, même si l'erreur lancée par le script n'est pas un objet Error.
static char *property(JSContext *context, JSValueConst object, const char *name, const char *missing) {
    JSValue value = JS_IsObject(object) ? JS_GetPropertyStr(context, object, name) : JS_UNDEFINED;
    const char *text = JS_IsUndefined(value) || JS_IsException(value) ? NULL : JS_ToCString(context, value);
    char *copy = strdup(text ? text : missing);
    if (text) JS_FreeCString(context, text);
    JS_FreeValue(context, value);
    JS_FreeValue(context, JS_GetException(context));
    return copy;
}

static char *describe(JSContext *context, JSValueConst error) {
    const char *plain = JS_ToCString(context, error);
    char *name = property(context, error, "name", "Error");
    char *stack = property(context, error, "stack", "");
    char *message = property(context, error, "message", plain ? plain : "");
    if (plain) JS_FreeCString(context, plain);
    char *text = NULL;
    if (name && stack && message) {
        for (char *c = name; *c; c++) if (*c == '\n') *c = ' ';
        for (char *c = stack; *c; c++) if (*c == '\n') *c = ' ';
        if (asprintf(&text, "%s\n%s\n%s", name, stack, message) < 0) text = NULL;
    }
    free(name);
    free(stack);
    free(message);
    return text;
}

char *led_script_eval(LEDScript *script, const char *source, size_t length, const char *file, double seconds, bool *failed) {
    JSContext *context = script->context;
    JS_UpdateStackTop(script->runtime);
    script->deadline = now() + seconds;
    JSValue result = JS_Eval(context, source, length, file, JS_EVAL_TYPE_GLOBAL);
    const char *text = JS_IsException(result) ? NULL : JS_ToCString(context, result);
    *failed = text == NULL;
    char *copy;
    if (text) {
        copy = strdup(text);
        JS_FreeCString(context, text);
    } else {
        JSValue error = JS_GetException(context);
        // Lire l'erreur peut exécuter du code du pilote : un court délai de plus, pas davantage.
        script->deadline = now() + 0.2;
        copy = describe(context, error);
        JS_FreeValue(context, error);
        JS_FreeValue(context, JS_GetException(context));
    }
    JS_FreeValue(context, result);
    return copy;
}
