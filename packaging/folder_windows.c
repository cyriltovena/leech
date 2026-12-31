// The Blood window owns the STA. Show the modal dialog on that thread.
#ifndef COBJMACROS
#define COBJMACROS
#endif
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <sherrors.h>
#include <stdint.h>
#include <string.h>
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

static BOOL shell_path_is(IShellItem *item, const wchar_t *path, size_t length) {
    PWSTR name = NULL;
    BOOL match = IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &name) == S_OK && name &&
        wcslen(name) == length && !_wcsnicmp(name, path, 1) && !wcsncmp(name + 1, path + 1, length - 1);
    CoTaskMemFree(name);
    return match;
}

// The Shell may capitalize "$Recycle.Bin" differently from the filesystem.
static const wchar_t bin_root[] = L":\\$Recycle.Bin\\";

static BOOL bin_path(const wchar_t *path, const wchar_t *original) {
    if (_wcsnicmp(path, original, 1) || _wcsnicmp(path + 1, bin_root, ARRAYSIZE(bin_root) - 1)) return FALSE;
    const wchar_t *sid = path + ARRAYSIZE(bin_root);
    const wchar_t *leaf = wcschr(sid, L'\\');
    return !wcsncmp(sid, L"S-1-", 4) && leaf && !wcsncmp(leaf, L"\\$R", 3) && leaf[3] && !wcschr(leaf + 1, L'\\');
}

static HANDLE open_cache(const wchar_t *path, uint64_t volume, const uint64_t id[2], BOOL receipt) {
    HANDLE h = CreateFileW(path, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
        NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (h == INVALID_HANDLE_VALUE) return NULL;
    FILE_ATTRIBUTE_TAG_INFO attrs;
    FILE_ID_INFO actual;
    wchar_t fs[16];
    size_t prefix = receipt ? ARRAYSIZE(bin_root) : 1;
    size_t capacity = wcslen(path) + 5; // \\?\ prefix and terminator
    wchar_t *final = capacity <= 32768 ? CoTaskMemAlloc(capacity * sizeof(wchar_t)) : NULL;
    BOOL match = final &&
        GetVolumeInformationByHandleW(h, NULL, 0, NULL, NULL, NULL, fs, ARRAYSIZE(fs)) && !wcscmp(fs, L"NTFS") &&
        GetFileInformationByHandleEx(h, FileAttributeTagInfo, &attrs, sizeof(attrs)) &&
        (attrs.FileAttributes & FILE_ATTRIBUTE_DIRECTORY) && !(attrs.FileAttributes & 0x00441400) &&
        GetFileInformationByHandleEx(h, FileIdInfo, &actual, sizeof(actual)) &&
        actual.VolumeSerialNumber == volume && !memcmp(&actual.FileId, id, sizeof(actual.FileId)) &&
        GetFinalPathNameByHandleW(h, final, (DWORD)capacity, 0) == capacity - 1 && !wcsncmp(final, L"\\\\?\\", 4) &&
        !_wcsnicmp(final + 4, path, prefix) && !wcscmp(final + 4 + prefix, path + prefix);
    CoTaskMemFree(final);
    if (match) return h;
    CloseHandle(h);
    return NULL;
}

// Called after confirmation and subtree revalidation. RecycleItem has no delete fallback here.
// 0 confirmed, 1 refused/failed, 2 cancelled, 3 outcome uncertain (do not retry).
int32_t leech_recycle_cache(const wchar_t *path, uint64_t volume, uint64_t low, uint64_t high) {
    if (!path || !volume || !(low | high) || !path[0] || path[1] != L':' || path[2] != L'\\') return 1;
    const wchar_t *slash = wcsrchr(path, L'\\');
    if (!slash[1]) return 1;
    if (FAILED(CoInitializeEx(NULL, COINIT_APARTMENTTHREADED))) return 1;
    int32_t result = 1;
    IShellItem *item = NULL, *parent = NULL, *bin = NULL, *moved = NULL;
    ITransferSource *source = NULL;
    PWSTR receipt = NULL;
    uint64_t id[] = { low, high };
    HANDLE original = NULL, after = NULL;
    if (SHGetKnownFolderItem(&FOLDERID_RecycleBinFolder, KF_FLAG_DEFAULT, NULL, &IID_IShellItem, (void **)&bin) != S_OK || !bin ||
        SHCreateItemFromParsingName(path, NULL, &IID_IShellItem, (void **)&item) != S_OK || !item ||
        !shell_path_is(item, path, wcslen(path)) || IShellItem_GetParent(item, &parent) != S_OK || !parent ||
        !shell_path_is(parent, path, slash == path + 2 ? 3 : slash - path) ||
        IShellItem_BindToHandler(parent, NULL, &BHID_Transfer, &IID_ITransferSource, (void **)&source) != S_OK || !source) goto done;

    // Keep the reviewed object open across the Shell call so its ID cannot be reused.
    original = open_cache(path, volume, id, FALSE);
    if (!original) goto done;
    HRESULT hr = ITransferSource_RecycleItem(source, item, bin, TSF_NORMAL, &moved);
    result = 3;
    if ((hr == S_OK || hr == COPYENGINE_S_DONT_PROCESS_CHILDREN) && moved &&
        IShellItem_GetDisplayName(moved, SIGDN_FILESYSPATH, &receipt) == S_OK && receipt && bin_path(receipt, path)) {
        after = open_cache(receipt, volume, id, TRUE);
        if (after && GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES &&
            GetLastError() == ERROR_FILE_NOT_FOUND) result = 0;
    } else if (!moved && (FAILED(hr) || hr == COPYENGINE_S_USER_IGNORED)) {
        after = open_cache(path, volume, id, FALSE);
        if (after) {
            result = hr == COPYENGINE_E_USER_CANCELLED || hr == COPYENGINE_E_CANCELLED ||
                hr == HRESULT_FROM_WIN32(ERROR_CANCELLED) || hr == COPYENGINE_S_USER_IGNORED ? 2 : 1;
        }
    }
done:
    if (after) CloseHandle(after);
    if (original) CloseHandle(original);
    CoTaskMemFree(receipt);
    if (moved) IShellItem_Release(moved);
    if (source) ITransferSource_Release(source);
    if (parent) IShellItem_Release(parent);
    if (item) IShellItem_Release(item);
    if (bin) IShellItem_Release(bin);
    CoUninitialize();
    return result;
}
