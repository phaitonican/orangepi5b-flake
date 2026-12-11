# Build U-Boot for the board from the package set that runs the build.
#
# `buildPkgs` is the package set of the build platform (native aarch64 on the
# board, x86_64 when cross-compiling). `targetSystem` is the board itself, not
# the build platform; the result is always U-Boot for the board.
{
  buildPkgs,
  targetSystem ? "aarch64-linux",
}:
buildPkgs.callPackage ./u-boot.nix {
  ubootPkgs =
    if buildPkgs.stdenv.hostPlatform.system == targetSystem then
      buildPkgs
    else
      buildPkgs.pkgsCross.aarch64-multiplatform;
}
