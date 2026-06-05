class RocksdbPinned < Formula
  desc "RocksDB pinned to 10.9.1 (C-API compatible with grocksdb v1.10.7)"
  homepage "https://rocksdb.org/"
  url "https://github.com/facebook/rocksdb/archive/refs/tags/v10.9.1.tar.gz"
  sha256 "e2e2e0254ddcb5338a58ba0723c90e792dbdca10aec520f7186e7b3a3e1c5223"
  license any_of: ["GPL-2.0-only", "Apache-2.0"]

  # Why pinned: grocksdb v1.10.7 (used by graphen's internal/kvstore/rocksdb)
  # builds against RocksDB 10.9.1 (see grocksdb build.sh: rocksdb_version="10.9.1").
  # RocksDB 11.x dropped C-API symbols such as
  # rocksdb_options_set_skip_checking_sst_file_sizes_on_db_open, so the default
  # Homebrew rocksdb (11.x) fails to compile against grocksdb. This formula tracks
  # the exact 10.x release the binding expects.

  depends_on "cmake" => :build
  depends_on "gflags"
  depends_on "lz4"
  depends_on "snappy"
  depends_on "zstd"

  uses_from_macos "bzip2"

  on_linux do
    depends_on "zlib-ng-compat"
  end

  def install
    # grocksdb only needs the shared library and headers; skip CLI tools and the
    # in-tree test suite to keep the build fast and minimize failure surface.
    args = %W[
      -DPORTABLE=ON
      -DUSE_RTTI=ON
      -DWITH_BENCHMARK_TOOLS=OFF
      -DWITH_TESTS=OFF
      -DWITH_TOOLS=OFF
      -DWITH_BZ2=ON
      -DWITH_LZ4=ON
      -DWITH_SNAPPY=ON
      -DWITH_ZLIB=ON
      -DWITH_ZSTD=ON
      -DROCKSDB_BUILD_SHARED=ON
      -DCMAKE_EXE_LINKER_FLAGS=-Wl,-rpath,#{rpath}
      -DZSTD_INCLUDE_DIRS=#{Formula["zstd"].include}
    ]
    system "cmake", "-S", ".", "-B", "build", *args, *std_cmake_args
    system "cmake", "--build", "build"
    system "cmake", "--install", "build"

    # RocksDB 10.9.1's CMake has MACOSX_RPATH on, so it stamps the shared lib
    # with @rpath/librocksdb.10.dylib and ignores CMAKE_INSTALL_NAME_DIR.
    # graphen links with -L but no -rpath, so an @rpath id is unresolvable at
    # launch ("no LC_RPATH's found"). Rewrite it to an absolute install name
    # (matching how Homebrew's own rocksdb 11.x ships) so the dylib resolves at
    # runtime with no rpath required. Re-sign ad-hoc since editing the Mach-O
    # header invalidates the signature on Apple Silicon.
    on_macos do
      dylib = lib/"librocksdb.#{version}.dylib"
      system "install_name_tool", "-id", "#{opt_lib}/librocksdb.10.dylib", dylib
      system "codesign", "--force", "--sign", "-", dylib
    end
  end

  test do
    # Verify headers + shared lib link, and that the C-API symbol that 11.x
    # dropped (the whole reason this formula exists) is present.
    (testpath/"test.cpp").write <<~CPP
      #include <rocksdb/options.h>
      #include <rocksdb/c.h>
      using namespace rocksdb;
      int main() {
        Options options;
        rocksdb_options_t *o = rocksdb_options_create();
        rocksdb_options_set_skip_checking_sst_file_sizes_on_db_open(o, 1);
        rocksdb_options_destroy(o);
        return 0;
      }
    CPP

    extra_args = []
    if OS.mac?
      extra_args << "-stdlib=libc++"
      extra_args << "-lstdc++"
    end
    system ENV.cxx, "test.cpp", "-o", "db_test", "-std=c++20", *extra_args,
                                "-L#{lib}", "-lrocksdb"
    system "./db_test"
  end
end
