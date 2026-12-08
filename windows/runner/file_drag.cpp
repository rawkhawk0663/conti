#include "file_drag.h"

#include <windows.h>
#include <ole2.h>
#include <shlobj.h>
#include <shobjidl.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <string>
#include <variant>

namespace {

std::wstring Widen(const std::string& s) {
  const int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0);
  if (n <= 0) return std::wstring();
  std::wstring w(static_cast<size_t>(n), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, &w[0], n);
  if (!w.empty() && w.back() == L'\0') w.pop_back();
  return w;
}

// Startet das Ziehen einer Datei, solange die Maustaste gedrückt ist.
// Windows zeichnet das Vorschaubild und übernimmt den Rest.
bool DragFile(const std::wstring& path) {
  OleInitialize(nullptr);  // schon initialisiert: S_FALSE, unschädlich
  IShellItem* item = nullptr;
  HRESULT hr = SHCreateItemFromParsingName(path.c_str(), nullptr, IID_PPV_ARGS(&item));
  if (FAILED(hr) || item == nullptr) return false;
  IDataObject* data = nullptr;
  hr = item->BindToHandler(nullptr, BHID_DataObject, IID_PPV_ARGS(&data));
  item->Release();
  if (FAILED(hr) || data == nullptr) return false;
  DWORD effect = DROPEFFECT_NONE;
  hr = SHDoDragDrop(nullptr, data, nullptr, DROPEFFECT_COPY, &effect);
  data->Release();
  return hr == DRAGDROP_S_DROP;
}

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel;

}  // namespace

void RegisterFileDragChannel(flutter::BinaryMessenger* messenger) {
  channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "conti/drag", &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() != "dragFile") {
          result->NotImplemented();
          return;
        }
        const auto* path = std::get_if<std::string>(call.arguments());
        if (path == nullptr || path->empty()) {
          result->Error("args", "Pfad fehlt");
          return;
        }
        result->Success(flutter::EncodableValue(DragFile(Widen(*path))));
      });
}
