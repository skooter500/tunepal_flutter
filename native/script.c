// Runs abc2svg in QuickJS.
#include "tunepal_core.h"

#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "quickjs.h"

struct tp_js
{
	JSRuntime *runtime;
	JSContext *context;
	time_t deadline;
};

// ABC files can carry their own scripts, so never let one run forever
static int interrupted(JSContext *context, void *opaque)
{
	(void) context;
	return time(NULL) > ((tp_js *) opaque)->deadline;
}

tp_js *tp_js_create(void)
{
	tp_js *js = (tp_js *) calloc(1, sizeof(tp_js));
	js->runtime = JS_NewRuntime();
	JS_SetMemoryLimit(js->runtime, 256u * 1024 * 1024);
	JS_SetMaxStackSize(js->runtime, 384 * 1024);
	JS_SetInterruptHandler(js->runtime, interrupted, js);
	js->context = JS_NewContext(js->runtime);
	return js;
}

void tp_js_free(tp_js *js)
{
	if (!js) return;
	JS_FreeContext(js->context);
	JS_FreeRuntime(js->runtime);
	free(js);
}

static char *tagged(JSContext *context, char tag, JSValue value)
{
	size_t length = 0;
	const char *text = JS_ToCStringLen(context, &length, value);
	char *out = (char *) malloc(length + 2);
	out[0] = tag;
	if (text) memcpy(out + 1, text, length);
	out[length + 1] = 0;
	if (text) JS_FreeCString(context, text);
	return out;
}

char *tp_js_eval(tp_js *js, const char *code, int32_t length, const char *name)
{
	char *out;
	// Dart may call from a different thread each time
	JS_UpdateStackTop(js->runtime);
	js->deadline = time(NULL) + 5;
	JSValue result = JS_Eval(js->context, code, (size_t) length, name, JS_EVAL_TYPE_GLOBAL);
	if (JS_IsException(result))
	{
		JSValue error = JS_GetException(js->context);
		out = tagged(js->context, '!', error);
		JS_FreeValue(js->context, error);
	}
	else
	{
		out = tagged(js->context, '+', result);
	}
	JS_FreeValue(js->context, result);
	return out;
}
