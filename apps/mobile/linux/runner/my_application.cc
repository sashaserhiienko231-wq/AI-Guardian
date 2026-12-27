#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* window_channel;
  FlMethodChannel* clipboard_channel;
  // The size of the window while it is not maximized.
  int width;
  int height;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// The application has its own theme switch, so the title bar follows it and not
// the theme of the desktop.
static void window_call_cb(FlMethodChannel* channel, FlMethodCall* call,
                           gpointer user_data) {
  FlValue* arguments = fl_method_call_get_args(call);
  FlValue* background =
      fl_value_get_type(arguments) == FL_VALUE_TYPE_MAP
          ? fl_value_lookup_string(arguments, "background")
          : nullptr;
  if (g_strcmp0(fl_method_call_get_name(call), "paintTitleBar") != 0 ||
      background == nullptr) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  const int64_t argb = fl_value_get_int(background);
  const int64_t light =
      ((argb >> 16) & 0xFF) + ((argb >> 8) & 0xFF) + (argb & 0xFF);
  g_object_set(gtk_settings_get_default(), "gtk-application-prefer-dark-theme",
               light < 384, nullptr);
  fl_method_call_respond_success(call, nullptr, nullptr);
}

static void image_received_cb(GtkClipboard* clipboard, GdkPixbuf* picture,
                              gpointer user_data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(user_data);
  g_autoptr(FlValue) file = nullptr;
  g_autofree gchar* png = nullptr;
  gsize size = 0;
  if (picture != nullptr &&
      gdk_pixbuf_save_to_buffer(picture, &png, &size, "png", nullptr,
                                nullptr)) {
    file = fl_value_new_uint8_list(reinterpret_cast<const uint8_t*>(png), size);
  }
  fl_method_call_respond_success(call, file, nullptr);
}

static void clipboard_call_cb(FlMethodChannel* channel, FlMethodCall* call,
                              gpointer user_data) {
  if (g_strcmp0(fl_method_call_get_name(call), "readImage") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  gtk_clipboard_request_image(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD),
                              image_received_cb, g_object_ref(call));
}

// The size of the window, next to the other data of this person.
static gchar* window_file() {
  return g_build_filename(g_get_user_data_dir(), APPLICATION_ID, "window.ini",
                          nullptr);
}

static void window_resized_cb(GtkWindow* window, GdkRectangle* allocation,
                              gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (!gtk_window_is_maximized(window)) {
    gtk_window_get_size(window, &self->width, &self->height);
  }
}

static gboolean window_closed_cb(GtkWindow* window, GdkEvent* event,
                                 gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  g_autofree gchar* path = window_file();
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_key_file_set_integer(file, "window", "width", self->width);
  g_key_file_set_integer(file, "window", "height", self->height);
  g_key_file_set_boolean(file, "window", "maximized",
                         gtk_window_is_maximized(window));
  g_key_file_save_to_file(file, path, nullptr);
  return FALSE;  // Flutter closes the window.
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  // A second start shows the window that is open already: two copies would
  // overwrite the saved checks of each other.
  GtkWindow* open_window =
      gtk_application_get_active_window(GTK_APPLICATION(application));
  if (open_window != nullptr) {
    gtk_window_present(open_window);
    return;
  }

  // Also without an installation, when the desktop does not know the icon.
  g_autofree gchar* program = g_file_read_link("/proc/self/exe", nullptr);
  if (program != nullptr) {
    g_autofree gchar* folder = g_path_get_dirname(program);
    g_autofree gchar* icon =
        g_build_filename(folder, "data", "icon.png", nullptr);
    gtk_window_set_default_icon_from_file(icon, nullptr);
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "AI Guardian");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "AI Guardian");
  }

  // The size of the last time. The place belongs to the desktop: Wayland tells
  // it to nobody.
  g_autofree gchar* path = window_file();
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr);
  self->width = g_key_file_get_integer(file, "window", "width", nullptr);
  self->height = g_key_file_get_integer(file, "window", "height", nullptr);
  if (self->width <= 0 || self->height <= 0) {
    self->width = 1280;
    self->height = 800;
  }
  gtk_window_set_default_size(window, self->width, self->height);
  if (g_key_file_get_boolean(file, "window", "maximized", nullptr)) {
    gtk_window_maximize(window);
  }
  g_signal_connect(window, "size-allocate", G_CALLBACK(window_resized_cb),
                   self);
  g_signal_connect(window, "delete-event", G_CALLBACK(window_closed_cb), self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#0A0F1B");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_set_size_request(GTK_WIDGET(view), 380, 520);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlBinaryMessenger* messenger =
      fl_engine_get_binary_messenger(fl_view_get_engine(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(messenger, "ai_guardian/window",
                                               FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel,
                                            window_call_cb, nullptr, nullptr);
  self->clipboard_channel = fl_method_channel_new(
      messenger, "ai_guardian/clipboard", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->clipboard_channel, clipboard_call_cb, nullptr, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->window_channel);
  g_clear_object(&self->clipboard_channel);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     static_cast<GApplicationFlags>(0),
                                     nullptr));
}
