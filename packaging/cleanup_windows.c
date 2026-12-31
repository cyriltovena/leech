// The desktop worker calls this only after reviewing the cache inventory again.
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <sherrors.h>
#include <stdint.h>
#include <wchar.h>

// Check the Shell's interpretation of the path and the full NTFS ID at handoff.
// A Shell operation still names a path and cannot lock out concurrent writers.
static BOOL same_cache(IShellItem *item, const wchar_t *path, const FILE_ID_INFO *expected) {
    PWSTR name = NULL;
    if (FAILED(IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &name))) return FALSE;
    BOOL same = wcscmp(name, path) == 0;
    CoTaskMemFree(name);
    if (!same) return FALSE;

    HANDLE dir = CreateFileW(path, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                             NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (dir == INVALID_HANDLE_VALUE) return FALSE;
    FILE_ID_INFO id;
    FILE_ATTRIBUTE_TAG_INFO info;
    same = GetFileInformationByHandleEx(dir, FileIdInfo, &id, sizeof(id)) &&
           !memcmp(&id, expected, sizeof(id)) &&
           GetFileInformationByHandleEx(dir, FileAttributeTagInfo, &info, sizeof(info)) &&
           (info.FileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT |
            FILE_ATTRIBUTE_OFFLINE | FILE_ATTRIBUTE_RECALL_ON_OPEN | FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS))
               == FILE_ATTRIBUTE_DIRECTORY;
    CloseHandle(dir);
    return same;
}

// RecycleItem returns an error when the volume cannot recycle. Never retry as a delete.
static BOOL recycle_cache(IShellItem *item, const wchar_t *path, const FILE_ID_INFO *expected) {
    IShellItem *parent = NULL, *bin = NULL, *recycled = NULL;
    ITransferSource *source = NULL;
    BOOL ok = FALSE;
    if (FAILED(IShellItem_GetParent(item, &parent)) ||
        FAILED(IShellItem_BindToHandler(parent, NULL, &BHID_Transfer, &IID_ITransferSource, (void **)&source)) ||
        FAILED(SHGetKnownFolderItem(&FOLDERID_RecycleBinFolder, KF_FLAG_DEFAULT, NULL,
                                    &IID_IShellItem, (void **)&bin)) ||
        !same_cache(item, path, expected)) goto done;
    HRESULT hr = ITransferSource_RecycleItem(source, item, bin, TSF_DELETE_RECYCLE_IF_POSSIBLE, &recycled);
    ok = (hr == S_OK || hr == COPYENGINE_S_DONT_PROCESS_CHILDREN) && recycled != NULL;
done:
    if (recycled) IShellItem_Release(recycled);
    if (bin) IShellItem_Release(bin);
    if (source) ITransferSource_Release(source);
    if (parent) IShellItem_Release(parent);
    return ok;
}

// Only the separate permanent confirmation reaches this operation. Fail without prompting for elevation.
static BOOL delete_cache(IShellItem *item, const wchar_t *path, const FILE_ID_INFO *expected) {
    IFileOperation *op = NULL;
    if (FAILED(CoCreateInstance(&CLSID_FileOperation, NULL, CLSCTX_INPROC_SERVER,
                                &IID_IFileOperation, (void **)&op))) return FALSE;
    BOOL aborted = TRUE;
    BOOL ok = SUCCEEDED(IFileOperation_SetOperationFlags(op, FOF_NO_UI | FOFX_EARLYFAILURE |
                        FOF_NORECURSEREPARSE)) &&
              SUCCEEDED(IFileOperation_DeleteItem(op, item, NULL)) && same_cache(item, path, expected) &&
              IFileOperation_PerformOperations(op) == S_OK &&
              SUCCEEDED(IFileOperation_GetAnyOperationsAborted(op, &aborted)) && !aborted;
    IFileOperation_Release(op);
    return ok;
}

// Return success only when the requested operation completed and the original path is gone.
int32_t leech_clean_cache(const wchar_t *path, uint64_t device, uint64_t low, uint64_t high, int32_t permanent) {
    if (!device || !(low | high) || (permanent != 0 && permanent != 1)) return 0;
    if (FAILED(CoInitializeEx(NULL, COINIT_APARTMENTTHREADED))) return 0;
    FILE_ID_INFO expected = { .VolumeSerialNumber = device };
    memcpy(expected.FileId.Identifier, &low, sizeof(low));
    memcpy(expected.FileId.Identifier + sizeof(low), &high, sizeof(high));
    IShellItem *item = NULL;
    BOOL ok = FALSE;
    if (SUCCEEDED(SHCreateItemFromParsingName(path, NULL, &IID_IShellItem, (void **)&item))) {
        ok = permanent ? delete_cache(item, path, &expected) : recycle_cache(item, path, &expected);
        IShellItem_Release(item);
    }
    ok = ok && GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES && GetLastError() == ERROR_FILE_NOT_FOUND;
    CoUninitialize();
    return ok;
}
