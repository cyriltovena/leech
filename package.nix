{ pkgs, shell }:
let
  inherit (pkgs) lib;
  arm = pkgs.stdenv.hostPlatform.isAarch64;
  blood = pkgs.llvmPackages.stdenv.mkDerivation {
    pname = "blood";
    version = "0.0.30";
    src = pkgs.fetchurl {
      url = "https://github.com/anomalyco/blood/releases/download/v0.0.30/blood-0.0.30-linux-${
        if arm then "arm64" else "x86_64"
      }.tar.gz";
      sha256 =
        if arm then
          "db755c912a1de54152ba1cb7bebcc0cf7266356416df4f29e650df3bae96a387"
        else
          "634709a5df3dcea0b6922ad6d48c426cfe92987f1457c4a13e678ab4915cf1ab";
    };
    sourceArchive = pkgs.fetchurl {
      url = "https://codeload.github.com/anomalyco/blood/tar.gz/refs/tags/v0.0.30";
      sha256 = "29e0f3b40f6ef090eb334f1909a25c95c7194065a64277b2a367e8b742040b26";
    };
    dontUnpack = true;
    dontFixup = true;
    dontStrip = true;
    installPhase = ''
      mkdir -p $out/bin
      tar xf $src -C $out/bin blood
      patchelf --set-interpreter ${pkgs.stdenv.cc.bintools.dynamicLinker} $out/bin/blood
      # The precompiled standard library is tied to the original ELF image.
      export HOME=$TMPDIR/home
      export BLOOD_CC=${pkgs.llvmPackages.clang}/bin/clang
      mkdir -p "$HOME" compiler-src
      tar xf $sourceArchive --strip-components=1 -C compiler-src
      cd compiler-src
      $out/bin/blood build --std-store $out/bin/std-store
    '';
    nativeBuildInputs = [
      pkgs.patchelf
      pkgs.llvmPackages.clang
    ];
  };
  deps =
    pkgs.runCommand "leech-blood-deps"
      {
        nativeBuildInputs = [
          blood
          pkgs.git
          pkgs.cacert
        ];
        outputHashMode = "recursive";
        outputHash = "sha256-paJkpd6fkwZS6pdiA5hxNRVh+i0F4VDtJPwEa+l6LEo=";
      }
      ''
        export HOME=$TMPDIR/home XDG_CACHE_HOME=$TMPDIR/cache
        mkdir -p "$HOME" project
        cd project
        cp ${./package.blood} package.blood
        cp ${./package.lock} package.lock
        blood pkg fetch
        mv "$XDG_CACHE_HOME/blood/v1/pkgs" "$out"
        rm -rf "$out/git" "$out/ffi-symbols"
      '';
in
pkgs.llvmPackages.stdenv.mkDerivation {
  pname = "leech";
  version = "unstable";
  src = lib.cleanSourceWith {
    src = ./.;
    filter = p: t: t == "regular" && (lib.hasSuffix ".blood" p || baseNameOf p == "package.lock");
  };
  nativeBuildInputs = [
    blood
    pkgs.llvmPackages.lld
    pkgs.makeWrapper
    pkgs.git
  ];
  BLOOD_CC = shell.BLOOD_CC;
  buildPhase = ''
    export HOME=$TMPDIR/home XDG_CACHE_HOME=$TMPDIR/cache
    mkdir -p "$HOME" "$XDG_CACHE_HOME/blood/v1"
    cp -R ${deps} "$XDG_CACHE_HOME/blood/v1/pkgs"
    chmod -R u+w "$XDG_CACHE_HOME/blood/v1/pkgs"
    blood pkg fetch --offline
    blood build leech.main --release -o leech
  '';
  doCheck = true;
  checkPhase = ''
    blood test
  '';
  installPhase = ''
    install -Dm755 leech $out/bin/leech
    install -Dm644 ${./LICENSE} $out/share/licenses/leech/LICENSE
    install -Dm644 ${./tools/blood-ui.LICENSE} $out/share/licenses/leech/Blood-UI.LICENSE
    install -Dm644 ${./packaging/Leech.svg} "$out/share/icons/hicolor/scalable/apps/leech.svg"
    install -Dm644 ${./packaging/leech.desktop} "$out/share/applications/leech.desktop"
    substituteInPlace "$out/share/applications/leech.desktop" \
      --replace-fail 'Exec=leech %f' "Exec=$out/bin/leech %f"
    wrapProgram $out/bin/leech --prefix PATH : ${
      lib.makeBinPath [
        pkgs.git
        pkgs.glib
        pkgs.xdg-utils
        pkgs.zenity
      ]
    }
  '';
  doInstallCheck = true;
  nativeInstallCheckInputs = [ pkgs.desktop-file-utils ];
  installCheckPhase = ''
    runHook preInstallCheck
    desktop-file-validate "$out/share/applications/leech.desktop"
    test -s "$out/share/icons/hicolor/scalable/apps/leech.svg"
    runHook postInstallCheck
  '';
  meta.mainProgram = "leech";
}
