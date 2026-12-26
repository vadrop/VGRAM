"""Select and validate the actual app Bazel built, never an IPA from a prior target."""
import os
import ICUImportCheck
import JSCImportCheck


IPA_PATH = 'bazel-bin/Telegram/Swiftgram.ipa'
APP_TARGETS = (None, 'Telegram/Swiftgram', '//Telegram:Swiftgram', 'Telegram:Swiftgram')


def validate_built_ipa(configuration, target, require_artifact=False):
    if target not in APP_TARGETS:
        if require_artifact:
            raise ValueError('Cannot export a Swiftgram IPA for non-app target: ' + target)
        return None
    if not os.path.isfile(IPA_PATH):
        if require_artifact:
            raise FileNotFoundError('Could not find the IPA at ' + IPA_PATH)
        return None
    if ICUImportCheck.run([IPA_PATH]) != 0:
        raise RuntimeError('ICU import check failed for ' + IPA_PATH)
    if JSCImportCheck.run(configuration, [IPA_PATH]) != 0:
        raise RuntimeError('JSC import check failed for ' + IPA_PATH)
    return IPA_PATH
