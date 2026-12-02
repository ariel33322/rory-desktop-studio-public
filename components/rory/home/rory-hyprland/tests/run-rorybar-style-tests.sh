#!/bin/sh
# RoryBar customization model, persistence and compatibility with older settings.
set -eu
project=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
trial=$(mktemp -d /tmp/rory-rorybar-style.XXXXXX)
trap 'rm -rf -- "$trial"' EXIT
cp "$project"/RoryBarStyle.js "$project"/RoryBarSettings.qml "$project"/TaskbarModel.js \
   "$project"/RoryTheme.js "$project"/SakuraDecoration.js "$project"/tests/tst_rorybar_style.qml "$trial/"
export QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software XDG_CONFIG_HOME="$trial"
runner=${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner}
"$runner" -input "$trial/tst_rorybar_style.qml" RoryBarStyle::test_defaults_reproduce_original_bar \
    RoryBarStyle::test_read_is_tolerant_and_edit_is_strict RoryBarStyle::test_reset_only_touches_its_category \
    RoryBarStyle::test_settings_persist RoryBarStyle::test_old_documents_stay_compatible
"$runner" -input "$trial/tst_rorybar_style.qml" RoryBarStyle::test_restart
