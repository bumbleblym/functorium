// Observe completed WPE buffers on the UI thread. Headless WPE no longer
// submits them through a Wayland compositor. Do not sample the JS clock.
#include <dlfcn.h>
#include <glib-object.h>
#include <stdio.h>
#include <stdlib.h>

static gboolean rendered(GSignalInvocationHint *hint, guint count,
                         const GValue *values, gpointer data) {
    gint64 timestamp = g_get_real_time();
    fprintf(stderr, "WPE buffer %" G_GINT64_FORMAT " %p\n",
            timestamp, g_value_get_object(&values[0]));
    return TRUE;
}

__attribute__((constructor)) static void observe(void) {
    GType (*view_type)(void) = dlsym(RTLD_DEFAULT, "wpe_view_get_type");
    if (!view_type) return;  // The launcher runs through shell scripts.
    unsetenv("LD_PRELOAD");
    GType type = view_type();
    g_type_class_ref(type);
    guint id = g_signal_lookup("buffer-rendered", type);
    if (!id || !g_signal_add_emission_hook(id, 0, rendered, NULL, NULL))
        g_error("Cannot observe WPE buffer delivery");
}
