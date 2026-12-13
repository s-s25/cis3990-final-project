#!/bin/sh
# Downloads the three MediaPipe pose models the app bundles, for a copy of the code that leaves them out.
# Google publishes them under the Apache 2.0 license. Each download is checked against the file we tested with.
#
#   sh FormCoach/tools/fetch_pose_models.sh

set -eu
mkdir -p "$(dirname "$0")/../FormCoach/Pose/Models"
cd "$(dirname "$0")/../FormCoach/Pose/Models"
base=https://storage.googleapis.com/mediapipe-models/pose_landmarker

fetch() {
    file="pose_landmarker_$1.task"
    if [ ! -f "$file" ]; then
        curl -fL --progress-bar -o "$file" "$base/pose_landmarker_$1/float16/$2/$file"
    fi
    if ! echo "$3  $file" | shasum -a 256 -c -; then
        rm -f "$file"
        echo "$file doesn't match the model we tested with." >&2
        exit 1
    fi
}

fetch lite 1 59929e1d1ee95287735ddd833b19cf4ac46d29bc7afddbbf6753c459690d574a
fetch full latest 4eaa5eb7a98365221087693fcc286334cf0858e2eb6e15b506aa4a7ecdcec4ad
fetch heavy 1 64437af838a65d18e5ba7a0d39b465540069bc8aae8308de3e318aad31fcbc7b
