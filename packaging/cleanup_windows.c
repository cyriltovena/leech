// The desktop worker submits each confirmed path directly to the Windows Shell.
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <sherrors.h>
#include <stdint.h>

// RecycleItem returns an error when the volume cannot recycle. Never retry as a delete.
static BOOL recycle_cache(IShellItem *item) {
    IShellItem *parent = NULL, *bin = NULL, *recycled = NULL;
    ITransferSource *source = NULL;
    BOOL ok = FALSE;
    if (FAILED(IShellItem_GetParent(item, &parent)) ||
        FAILED(IShellItem_BindToHandler(parent, NULL, &BHID_Transfer, &IID_ITransferSource, (void **)&source)) ||
        FAILED(SHGetKnownFolderItem(&FOLDERID_RecycleBinFolder, KF_FLAG_DEFAULT, NULL,
                                    &IID_IShellItem, (void **)&bin))) goto done;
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
static BOOL delete_cache(IShellItem *item) {
    IFileOperation *op = NULL;
    if (FAILED(CoCreateInstance(&CLSID_FileOperation, NULL, CLSCTX_INPROC_SERVER,
                                &IID_IFileOperation, (void **)&op))) return FALSE;
    BOOL aborted = TRUE;
    BOOL ok = SUCCEEDED(IFileOperation_SetOperationFlags(op, FOF_NO_UI | FOFX_EARLYFAILURE |
                        FOF_NORECURSEREPARSE)) &&
              SUCCEEDED(IFileOperation_DeleteItem(op, item, NULL)) &&
              IFileOperation_PerformOperations(op) == S_OK &&
              SUCCEEDED(IFileOperation_GetAnyOperationsAborted(op, &aborted)) && !aborted;
    IFileOperation_Release(op);
    return ok;
}

// Return success only when the requested operation completed and the original path is gone.
int32_t leech_clean_cache(const wchar_t *path, int32_t permanent) {
    if (permanent != 0 && permanent != 1) return 0;
    if (FAILED(CoInitializeEx(NULL, COINIT_APARTMENTTHREADED))) return 0;
    IShellItem *item = NULL;
    BOOL ok = FALSE;
    if (SUCCEEDED(SHCreateItemFromParsingName(path, NULL, &IID_IShellItem, (void **)&item))) {
        ok = permanent ? delete_cache(item) : recycle_cache(item);
        IShellItem_Release(item);
    }
    ok = ok && GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES && GetLastError() == ERROR_FILE_NOT_FOUND;
    CoUninitialize();
    return ok;
}
