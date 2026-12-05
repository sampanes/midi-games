#include "flutter_window.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <commdlg.h>
#include <shlobj.h>

#include <iterator>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  flutter::MethodChannel<flutter::EncodableValue> song_files(
      flutter_controller_->engine()->messenger(), "key_games/song_files",
      &flutter::StandardMethodCodec::GetInstance());
  song_files.SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "libraryDirectory") {
      PWSTR folder = nullptr;
      if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &folder))) {
        result->Error("storage", "Song library storage is unavailable.");
        return;
      }
      const std::string path = Utf8FromUtf16(folder) + "\\Key Games\\songs";
      CoTaskMemFree(folder);
      result->Success(flutter::EncodableValue(path));
    } else if (call.method_name() == "pickSongPack") {
      wchar_t file[32768] = {};
      OPENFILENAMEW picker = {};
      picker.lStructSize = sizeof(picker);
      picker.hwndOwner = GetHandle();
      picker.lpstrFilter = L"Key Games song packs\0*.keygames.json;*.json\0\0";
      picker.lpstrFile = file;
      picker.nMaxFile = static_cast<DWORD>(std::size(file));
      picker.lpstrTitle = L"Import a song pack";
      picker.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
      if (GetOpenFileNameW(&picker)) {
        result->Success(flutter::EncodableValue(Utf8FromUtf16(file)));
      } else if (CommDlgExtendedError() != 0) {
        result->Error("picker", "The system file picker is unavailable.");
      } else {
        result->Success();
      }
    } else {
      result->NotImplemented();
    }
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
