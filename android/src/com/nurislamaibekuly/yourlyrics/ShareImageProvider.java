package com.nurislamaibekuly.yourlyrics;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileNotFoundException;

public class ShareImageProvider extends ContentProvider {
    static final String SUBDIR = "shared_lyrics";

    // The only folder in the cache this provider hands files out of.
    protected String folder() {
        return SUBDIR;
    }

    protected String type() {
        return "image/png";
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    private File resolveFile(Uri uri) throws FileNotFoundException {
        Context context = getContext();
        if (context == null || uri == null) {
            throw new FileNotFoundException("Invalid URI");
        }
        String name = uri.getLastPathSegment();
        if (name == null || name.isEmpty() || name.contains("/") || name.contains("\\") || name.contains("..")) {
            throw new FileNotFoundException("Invalid filename");
        }
        File dir = new File(context.getCacheDir(), folder());
        File file = new File(dir, name);
        try {
            String dirCanon = dir.getCanonicalPath();
            String fileCanon = file.getCanonicalPath();
            if (!fileCanon.startsWith(dirCanon + File.separator)) {
                throw new FileNotFoundException("Path outside shared directory");
            }
        } catch (FileNotFoundException e) {
            throw e;
        } catch (Throwable t) {
            throw new FileNotFoundException("Could not resolve file");
        }
        if (!file.isFile()) {
            throw new FileNotFoundException("File not found: " + name);
        }
        return file;
    }

    @Override
    public String getType(Uri uri) {
        return type();
    }

    @Override
    public String[] getStreamTypes(Uri uri, String mimeTypeFilter) {
        if (mimeTypeFilter == null || mimeTypeFilter.isEmpty()
                || mimeTypeFilter.equals("*/*")
                || mimeTypeFilter.equals(type().substring(0, type().indexOf('/')) + "/*")
                || mimeTypeFilter.equals(type())) {
            return new String[] { type() };
        }
        return null;
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        File file = resolveFile(uri);
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection, String[] selectionArgs, String sortOrder) {
        File file;
        try {
            file = resolveFile(uri);
        } catch (FileNotFoundException e) {
            return null;
        }
        String[] cols = (projection != null && projection.length > 0)
                ? projection
                : new String[] { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE };
        String[] outCols = new String[cols.length];
        Object[] outVals = new Object[cols.length];
        int count = 0;
        for (String col : cols) {
            if (OpenableColumns.DISPLAY_NAME.equals(col)) {
                outCols[count] = OpenableColumns.DISPLAY_NAME;
                outVals[count] = file.getName();
                count++;
            } else if (OpenableColumns.SIZE.equals(col)) {
                outCols[count] = OpenableColumns.SIZE;
                outVals[count] = file.length();
                count++;
            }
        }
        String[] finalCols = new String[count];
        Object[] finalVals = new Object[count];
        System.arraycopy(outCols, 0, finalCols, 0, count);
        System.arraycopy(outVals, 0, finalVals, 0, count);
        MatrixCursor cursor = new MatrixCursor(finalCols, 1);
        cursor.addRow(finalVals);
        return cursor;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        throw new UnsupportedOperationException("Read-only provider");
    }

    @Override
    public int delete(Uri uri, String selection, String[] selectionArgs) {
        throw new UnsupportedOperationException("Read-only provider");
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection, String[] selectionArgs) {
        throw new UnsupportedOperationException("Read-only provider");
    }
}
