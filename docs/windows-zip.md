# Windows ZIP release checks

The Windows workflow packages `dist`, writes `SHA256SUMS` and compares all six extracted files with the originals. It checks the extracted Leech version against `updates.blood` and the 32×32 icon against `packaging/Leech.ico`. On Windows Server 2025 it runs `Leech.exe` from `Leech essai é` with `--time` on a disposable 1,000-byte file. Runs outside pull requests publish the tested ZIP and checksum in the `windows-zip-candidate` artifact.

Validate the ZIP on a supported Windows x64 installation with a standard account. A restricted `PATH` still exposes installed system runtimes. Use the exact candidate ZIP and its SHA-256 from the release producer. For a published build, use the matching entry in the release's `SHA256SUMS`.

1. Record the Windows edition and build, CPU model and x86-64-v3 support. Check the CPU's documented features or the features exposed to the guest on a VM. Skip launch if support is missing or unknown. Record the initial runtime version or absence in 64-bit Windows PowerShell.

   ```powershell
   Get-CimInstance Win32_OperatingSystem | Select-Object Caption, BuildNumber, OSArchitecture
   Get-CimInstance Win32_Processor | Select-Object Name
   $runtime = "$env:SystemRoot\System32\VCRUNTIME140.dll"
   if (Test-Path $runtime) { (Get-Item $runtime).VersionInfo.FileVersion } else { 'Missing' }
   ```

2. In the download directory, substitute the candidate filename below. Compare the hash with the expected digest and stop on any mismatch. In Explorer, use **Extract All** into a new folder named `Leech essai é` in the user profile.

   ```powershell
   Get-FileHash -Algorithm SHA256 -LiteralPath .\leech-0.1.12-windows-x64.zip
   ```

3. From the extracted folder, record the signature status and publisher. The preview is unsigned. Record any Windows warning or block and respect local policy.

   ```powershell
   Get-AuthenticodeSignature -LiteralPath .\Leech.exe |
       Select-Object Status, @{Name='Publisher'; Expression={$_.SignerCertificate.Subject}}
   ```

4. Create a separate folder named `Données test` with one 1,000-byte file. Drag the folder onto **Leech.exe**. Check that the first window shows the sample path and one file totaling 1 KB. Close the window and verify that the process exits. If Windows reports a missing VCRUNTIME140.dll, record the failure, have an administrator install or repair the [Microsoft Visual C++ x64 runtime](https://aka.ms/vc14/vc_redist.x64.exe), then retry as the standard user.
5. For the upgrade, repeat the checks with the previous Windows ZIP. After exit, move the old folder aside and extract the verified candidate into the original path. Repeat the launch, scan and exit checks. To remove Leech, quit it and delete only the extracted copies in Explorer. Check that the sample file is intact.

Record the ZIP names and hashes, configuration, runtime before and after recovery, signature, first launch, scan, exit, upgrade and removal results for each run. Mark each check passed, failed or untested, with the reason for missing coverage.
