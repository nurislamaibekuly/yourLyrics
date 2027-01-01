package com.nurislamaibekuly.yourlyrics;

// Lets Android's installer read the downloaded update.
public final class UpdateProvider extends ShareImageProvider {
    @Override
    protected String folder() {
        return UpdateHelper.FOLDER;
    }

    @Override
    protected String type() {
        return UpdateHelper.APK_TYPE;
    }
}
