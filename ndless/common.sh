# Shared by ndless/target.sh and ndless/host.sh.
NDLESS_REPO=https://github.com/ndless-nspire/Ndless.git
NDLESS_COMMIT=37d61aa22762171ffc9b0abf2565f13d09aec70f
BOOST_VERSION=1.87.0
fetch_ndless() { # into $PWD/Ndless
  [ -d Ndless/.git ] && return 0
  git init -q Ndless
  git -C Ndless fetch -q --depth 1 "$NDLESS_REPO" "$NDLESS_COMMIT"
  git -C Ndless checkout -q FETCH_HEAD
  git -C Ndless submodule update -q --init --recursive --depth 1
}
