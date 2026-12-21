#include "native_window.h"

#include <dxgi.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <optional>
#include <string>
#include <vector>

#include "utils.h"

namespace {

constexpr int kGetAdvancedColorInfo = 9;
constexpr int kSetAdvancedColorState = 10;
constexpr int kGetAdvancedColorInfo2 = 15;
constexpr int kSetHdrState = 16;

struct AdvancedColorInfo {
  DISPLAYCONFIG_DEVICE_INFO_HEADER header;
  UINT32 flags;
  UINT32 color_encoding;
  UINT32 bits_per_color_channel;
};

struct AdvancedColorInfo2 {
  DISPLAYCONFIG_DEVICE_INFO_HEADER header;
  UINT32 flags;
  UINT32 color_encoding;
  UINT32 bits_per_color_channel;
  UINT32 active_color_mode;
};

struct SetColorState {
  DISPLAYCONFIG_DEVICE_INFO_HEADER header;
  UINT32 flags;
};

struct Target {
  LUID adapter;
  UINT32 id;
};

std::optional<Target> TargetForDevice(const wchar_t* device) {
  UINT32 path_count = 0, mode_count = 0;
  if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &path_count, &mode_count) != ERROR_SUCCESS) {
    return std::nullopt;
  }
  std::vector<DISPLAYCONFIG_PATH_INFO> paths(path_count);
  std::vector<DISPLAYCONFIG_MODE_INFO> modes(mode_count);
  if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &path_count, paths.data(), &mode_count, modes.data(),
                         nullptr) != ERROR_SUCCESS) {
    return std::nullopt;
  }
  for (UINT32 i = 0; i < path_count; i++) {
    const auto& path = paths[i];
    DISPLAYCONFIG_SOURCE_DEVICE_NAME source = {};
    source.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME;
    source.header.size = sizeof(source);
    source.header.adapterId = path.sourceInfo.adapterId;
    source.header.id = path.sourceInfo.id;
    if (DisplayConfigGetDeviceInfo(&source.header) != ERROR_SUCCESS) continue;
    if (wcscmp(source.viewGdiDeviceName, device) == 0) {
      return Target{path.targetInfo.adapterId, path.targetInfo.id};
    }
  }
  return std::nullopt;
}

std::optional<Target> TargetFor(HWND window) {
  MONITORINFOEXW mi = {};
  mi.cbSize = sizeof(mi);
  if (!GetMonitorInfoW(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &mi)) return std::nullopt;
  return TargetForDevice(mi.szDevice);
}

struct Monitor {
  HMONITOR handle;
  MONITORINFOEXW info;
};

std::vector<Monitor> EnumMonitors() {
  std::vector<Monitor> list;
  EnumDisplayMonitors(
      nullptr, nullptr,
      [](HMONITOR handle, HDC, LPRECT, LPARAM data) -> BOOL {
        Monitor monitor = {handle, {}};
        monitor.info.cbSize = sizeof(monitor.info);
        if (GetMonitorInfoW(handle, &monitor.info)) reinterpret_cast<std::vector<Monitor>*>(data)->push_back(monitor);
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&list));
  return list;
}

std::string FriendlyName(const wchar_t* device) {
  const auto target = TargetForDevice(device);
  if (!target) return "";
  DISPLAYCONFIG_TARGET_DEVICE_NAME name = {};
  name.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_TARGET_NAME;
  name.header.size = sizeof(name);
  name.header.adapterId = target->adapter;
  name.header.id = target->id;
  if (DisplayConfigGetDeviceInfo(&name.header) != ERROR_SUCCESS) return "";
  return Utf8FromUtf16(name.monitorFriendlyDeviceName);
}

template <typename T>
void InitHeader(T& info, int type, const Target& target) {
  info.header.type = static_cast<DISPLAYCONFIG_DEVICE_INFO_TYPE>(type);
  info.header.size = sizeof(T);
  info.header.adapterId = target.adapter;
  info.header.id = target.id;
}

}

NativeWindow::NativeWindow(HWND window, flutter::BinaryMessenger* messenger) : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "zerk/window", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    const auto* arg = std::get_if<bool>(call.arguments());
    if (method == "isFullScreen") {
      result->Success(flutter::EncodableValue(fullscreen_));
    } else if (method == "setFullScreen" && arg) {
      SetFullScreen(*arg);
      result->Success();
    } else if (method == "hdrStatus") {
      const auto status = GetHdrStatus();
      result->Success(flutter::EncodableValue(flutter::EncodableMap{
          {flutter::EncodableValue("supported"), flutter::EncodableValue(status.supported)},
          {flutter::EncodableValue("enabled"), flutter::EncodableValue(status.enabled)},
      }));
    } else if (method == "setHdr" && arg) {
      result->Success(flutter::EncodableValue(SetHdr(*arg)));
    } else if (method == "close") {
      result->Success(flutter::EncodableValue(PostMessage(window_, WM_CLOSE, 0, 0) != 0));
    } else if (method == "fitToWorkArea") {
      result->Success(flutter::EncodableValue(FitToWorkArea()));
    } else if (method == "monitors") {
      result->Success(flutter::EncodableValue(ListMonitors()));
    } else if (method == "gpus") {
      result->Success(flutter::EncodableValue(ListGpus()));
    } else if (const auto* device = std::get_if<std::string>(call.arguments()); method == "moveToMonitor" && device) {
      result->Success(flutter::EncodableValue(MoveToMonitor(*device)));
    } else {
      result->NotImplemented();
    }
  });
}

NativeWindow::~NativeWindow() {
  channel_->SetMethodCallHandler(nullptr);
  if (hdr_enabled_by_app_) SetHdr(false);
}

void NativeWindow::SetFullScreen(bool fullscreen) {
  if (fullscreen == fullscreen_) return;
  if (fullscreen) {
    MONITORINFO mi = {sizeof(mi)};
    if (!GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST), &mi)) return;
    saved_placement_.length = sizeof(saved_placement_);
    GetWindowPlacement(window_, &saved_placement_);
    saved_style_ = GetWindowLongPtr(window_, GWL_STYLE);
    SetWindowLongPtr(window_, GWL_STYLE, saved_style_ & ~(WS_OVERLAPPEDWINDOW | WS_MAXIMIZE));
    const RECT& rc = mi.rcMonitor;
    SetWindowPos(window_, HWND_TOP, rc.left, rc.top, rc.right - rc.left, rc.bottom - rc.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    SetWindowLongPtr(window_, GWL_STYLE, (saved_style_ | WS_OVERLAPPEDWINDOW) & ~WS_MAXIMIZE);
    SetWindowPlacement(window_, &saved_placement_);
    SetWindowPos(window_, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  }
  fullscreen_ = fullscreen;
  if (!fullscreen) FitToWorkArea();
  if (GetForegroundWindow() == window_) FocusContent();
}

void NativeWindow::FocusContent() {
  for (HWND child = GetWindow(window_, GW_CHILD); child; child = GetWindow(child, GW_HWNDNEXT)) {
    if (IsWindowVisible(child)) {
      SetFocus(child);
      return;
    }
  }
  SetFocus(window_);
}

flutter::EncodableList NativeWindow::ListGpus() const {
  flutter::EncodableList list;
  IDXGIFactory1* factory = nullptr;
  if (FAILED(CreateDXGIFactory1(__uuidof(IDXGIFactory1), reinterpret_cast<void**>(&factory)))) return list;
  std::vector<std::string> seen;
  IDXGIAdapter1* adapter = nullptr;
  for (UINT i = 0; factory->EnumAdapters1(i, &adapter) != DXGI_ERROR_NOT_FOUND; i++) {
    DXGI_ADAPTER_DESC1 desc;
    if (SUCCEEDED(adapter->GetDesc1(&desc)) && !(desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE)) {
      const std::string name = Utf8FromUtf16(desc.Description);
      if (!name.empty() && std::find(seen.begin(), seen.end(), name) == seen.end()) {
        seen.push_back(name);
        list.push_back(flutter::EncodableValue(name));
      }
    }
    adapter->Release();
  }
  factory->Release();
  return list;
}

flutter::EncodableList NativeWindow::ListMonitors() const {
  flutter::EncodableList list;
  const HMONITOR current = MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST);
  for (const auto& monitor : EnumMonitors()) {
    const RECT& rc = monitor.info.rcMonitor;
    int width = rc.right - rc.left, height = rc.bottom - rc.top, hz = 0;
    DEVMODEW mode = {};
    mode.dmSize = sizeof(mode);
    if (EnumDisplaySettingsW(monitor.info.szDevice, ENUM_CURRENT_SETTINGS, &mode)) {
      width = static_cast<int>(mode.dmPelsWidth);
      height = static_cast<int>(mode.dmPelsHeight);
      hz = static_cast<int>(mode.dmDisplayFrequency);
    }
    list.push_back(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue("device"), flutter::EncodableValue(Utf8FromUtf16(monitor.info.szDevice))},
        {flutter::EncodableValue("name"), flutter::EncodableValue(FriendlyName(monitor.info.szDevice))},
        {flutter::EncodableValue("width"), flutter::EncodableValue(width)},
        {flutter::EncodableValue("height"), flutter::EncodableValue(height)},
        {flutter::EncodableValue("hz"), flutter::EncodableValue(hz)},
        {flutter::EncodableValue("primary"), flutter::EncodableValue((monitor.info.dwFlags & MONITORINFOF_PRIMARY) != 0)},
        {flutter::EncodableValue("current"), flutter::EncodableValue(monitor.handle == current)},
    }));
  }
  return list;
}

bool NativeWindow::FitToWorkArea() {
  if (fullscreen_ || IsZoomed(window_) || IsIconic(window_)) return false;
  MONITORINFO mi = {sizeof(mi)};
  if (!GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST), &mi)) return false;
  RECT rc = {};
  GetWindowRect(window_, &rc);
  const RECT& work = mi.rcWork;
  const LONG slack = 16;
  if (rc.left >= work.left - slack && rc.top >= work.top && rc.right <= work.right + slack &&
      rc.bottom <= work.bottom + slack) {
    return false;
  }
  const LONG work_w = work.right - work.left, work_h = work.bottom - work.top;
  LONG w = rc.right - rc.left, h = rc.bottom - rc.top;
  if (w > work_w || h > work_h) {
    const double scale = (std::min)(work_w * 0.9 / w, work_h * 0.9 / h);
    w = static_cast<LONG>(w * scale);
    h = static_cast<LONG>(h * scale);
  }
  SetWindowPos(window_, nullptr, work.left + (work_w - w) / 2, work.top + (work_h - h) / 2, w, h,
               SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOACTIVATE);
  return true;
}

bool NativeWindow::MoveToMonitor(const std::string& device) {
  for (const auto& monitor : EnumMonitors()) {
    if (Utf8FromUtf16(monitor.info.szDevice) != device) continue;
    if (monitor.handle == MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST)) return true;
    const bool fullscreen = fullscreen_;
    if (fullscreen) SetFullScreen(false);
    const bool maximized = IsZoomed(window_) != 0;
    if (maximized || IsIconic(window_)) ShowWindow(window_, SW_RESTORE);
    RECT rc = {};
    GetWindowRect(window_, &rc);
    const RECT& work = monitor.info.rcWork;
    const LONG work_w = work.right - work.left, work_h = work.bottom - work.top;
    const LONG w = (std::min)(rc.right - rc.left, work_w), h = (std::min)(rc.bottom - rc.top, work_h);
    SetWindowPos(window_, nullptr, work.left + (work_w - w) / 2, work.top + (work_h - h) / 2, w, h,
                 SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOACTIVATE);
    if (maximized) ShowWindow(window_, SW_MAXIMIZE);
    if (fullscreen) SetFullScreen(true);
    return true;
  }
  return false;
}

NativeWindow::HdrStatus NativeWindow::GetHdrStatus() const {
  HdrStatus status;
  const auto target = TargetFor(window_);
  if (!target) return status;

  AdvancedColorInfo2 info2 = {};
  InitHeader(info2, kGetAdvancedColorInfo2, *target);
  if (DisplayConfigGetDeviceInfo(&info2.header) == ERROR_SUCCESS) {
    status.supported = (info2.flags & (1u << 4)) != 0;
    status.enabled = info2.active_color_mode == 2;
    return status;
  }
  AdvancedColorInfo info = {};
  InitHeader(info, kGetAdvancedColorInfo, *target);
  if (DisplayConfigGetDeviceInfo(&info.header) == ERROR_SUCCESS) {
    const bool wide_color_only = (info.flags & (1u << 2)) != 0;
    status.supported = (info.flags & 1u) != 0 && !wide_color_only;
    status.enabled = (info.flags & (1u << 1)) != 0 && !wide_color_only;
  }
  return status;
}

bool NativeWindow::SetHdr(bool enabled) {
  const auto target = TargetFor(window_);
  if (!target) return false;
  const auto before = GetHdrStatus();
  if (!before.supported) return false;
  if (before.enabled == enabled) {
    if (!enabled) hdr_enabled_by_app_ = false;
    return true;
  }

  SetColorState state = {};
  InitHeader(state, kSetHdrState, *target);
  state.flags = enabled ? 1u : 0u;
  LONG rc = DisplayConfigSetDeviceInfo(&state.header);
  if (rc != ERROR_SUCCESS) {
    InitHeader(state, kSetAdvancedColorState, *target);
    rc = DisplayConfigSetDeviceInfo(&state.header);
  }
  if (rc != ERROR_SUCCESS) return false;
  hdr_enabled_by_app_ = enabled;
  return true;
}
