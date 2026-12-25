// The Blood window owns the STA. Show the modal dialog on that thread.
#ifndef COBJMACROS
#define COBJMACROS
#endif
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <stdint.h>
#include <wchar.h>

// Defined by the pinned Blood UI Windows backend.
extern void *ui_win_hwnd_for_host(uint64_t host);

// Empty start opens This PC. Return UTF-16 units, zero for Cancel, or -1 on error.
int32_t leech_pick_folder(uint64_t host, const wchar_t *start, wchar_t *out, uint64_t capacity) {
    HWND owner = ui_win_hwnd_for_host(host);
    if (!owner) return -1;
    IFileOpenDialog *dialog = NULL;
    IShellItem *initial = NULL, *selected = NULL;
    PWSTR path = NULL;
    FILEOPENDIALOGOPTIONS options;
    int32_t result = -1;
    HRESULT hr = CoCreateInstance(&CLSID_FileOpenDialog, NULL, CLSCTX_INPROC_SERVER,
                                  &IID_IFileOpenDialog, (void **)&dialog);
    if (FAILED(hr)) return -1;
    if (FAILED(IFileOpenDialog_GetOptions(dialog, &options)) ||
        FAILED(IFileOpenDialog_SetOptions(dialog, options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM |
            FOS_PATHMUSTEXIST | FOS_NOCHANGEDIR | FOS_DONTADDTORECENT))) goto done;

    hr = *start ? SHCreateItemFromParsingName(start, NULL, &IID_IShellItem, (void **)&initial)
                : SHGetKnownFolderItem(&FOLDERID_ComputerFolder, KF_FLAG_DEFAULT, NULL,
                                       &IID_IShellItem, (void **)&initial);
    if (FAILED(hr) || FAILED(IFileOpenDialog_SetFolder(dialog, initial))) goto done;
    IFileOpenDialog_SetTitle(dialog, L"Choose a drive or folder to scan");
    IFileOpenDialog_SetOkButtonLabel(dialog, L"Scan");
    hr = IFileOpenDialog_Show(dialog, owner);
    if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) result = 0;
    if (FAILED(hr) || FAILED(IFileOpenDialog_GetResult(dialog, &selected)) ||
        FAILED(IShellItem_GetDisplayName(selected, SIGDN_FILESYSPATH, &path))) goto done;

    size_t len = wcslen(path);
    if (len && len <= capacity && len <= INT32_MAX) {
        wmemcpy(out, path, len);
        result = (int32_t)len;
    }
done:
    CoTaskMemFree(path);
    if (selected) IShellItem_Release(selected);
    if (initial) IShellItem_Release(initial);
    IFileOpenDialog_Release(dialog);
    return result;
}
