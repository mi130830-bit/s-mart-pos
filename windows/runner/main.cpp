#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

#include <desktop_multi_window/desktop_multi_window_plugin.h>
#include <screen_retriever_windows/screen_retriever_windows_plugin_c_api.h>
#include <window_manager/window_manager_plugin.h>

// ✅ ลงทะเบียนเฉพาะ Plugin ที่ปลอดภัยสำหรับหน้าต่างที่ 2 (Customer Display)
// หมายเหตุ: desktop_multi_window 0.3.0 ลงทะเบียน InternalMultiWindowPlugin ให้หน้าต่างลูกเองแล้ว
// ห้ามเรียก DesktopMultiWindowPluginRegisterWithRegistrar ซ้ำ และห้ามเก็บ static MethodChannel
// ข้ามหน้าต่างลูกที่ถูก Destroy (ป้องกัน Access Violation 0xc0000005 เมื่อปิดแล้วเปิดจอ 2 ใหม่)
void RegisterPluginsForSecondaryWindow(flutter::PluginRegistry* registry) {
  WindowManagerPluginRegisterWithRegistrar(
      registry->GetRegistrarForPlugin("WindowManagerPlugin"));
  ScreenRetrieverWindowsPluginCApiRegisterWithRegistrar(
      registry->GetRegistrarForPlugin("ScreenRetrieverWindowsPluginCApi"));
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Callback นี้จะทำงานทุกครั้งที่จอ 2 ถูกสร้างใหม่
  DesktopMultiWindowSetWindowCreatedCallback([](void *controller) {
    auto *flutter_view_controller =
        static_cast<flutter::FlutterViewController *>(controller);
    if (flutter_view_controller && flutter_view_controller->engine()) {
      RegisterPluginsForSecondaryWindow(flutter_view_controller->engine());
    }
  });

  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"s_link", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
