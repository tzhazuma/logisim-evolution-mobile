package com.logisim.evolution.mobile;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.content.pm.ProviderInfo;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;

/** Read-only content provider exposing cached circuit exports for sharing. */
public final class CircFileProvider extends ContentProvider {

    static final String AUTHORITY_SUFFIX = ".fileprovider";

    static Uri getUriForFile(Context context, File file) {
        final File directory = shareDirectory(context);
        final String directoryPath;
        final String filePath;
        try {
            directoryPath = directory.getCanonicalPath();
            filePath = file.getCanonicalPath();
        } catch (IOException error) {
            throw new IllegalArgumentException("Cannot resolve share file", error);
        }
        if (!new File(filePath).getParentFile().getAbsolutePath()
                .equals(new File(directoryPath).getAbsolutePath())) {
            throw new IllegalArgumentException("File is not in the share cache directory");
        }
        return new Uri.Builder()
                .scheme("content")
                .authority(context.getPackageName() + AUTHORITY_SUFFIX)
                .appendPath(CircExportHelper.SHARE_DIR)
                .appendPath(file.getName())
                .build();
    }

    private static File shareDirectory(Context context) {
        return new File(context.getCacheDir(), CircExportHelper.SHARE_DIR);
    }

    @Override
    public void attachInfo(Context context, ProviderInfo info) {
        super.attachInfo(context, info);
        if (info.exported) {
            throw new SecurityException("Provider must not be exported");
        }
        if (!info.grantUriPermissions) {
            throw new SecurityException("Provider must grant uri permissions");
        }
    }

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection,
            String[] selectionArgs, String sortOrder) {
        final File file = resolve(uri);
        final String[] columns = projection == null
                ? new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE}
                : projection;
        final MatrixCursor cursor = new MatrixCursor(columns, 1);
        final Object[] row = new Object[columns.length];
        for (int i = 0; i < columns.length; i++) {
            if (OpenableColumns.DISPLAY_NAME.equals(columns[i])) {
                row[i] = file.getName();
            } else if (OpenableColumns.SIZE.equals(columns[i])) {
                row[i] = file.length();
            }
        }
        cursor.addRow(row);
        return cursor;
    }

    @Override
    public String getType(Uri uri) {
        final File file = resolve(uri);
        final String name = file.getName();
        if (name.endsWith(".png")) {
            return "image/png";
        }
        if (name.endsWith(".pdf")) {
            return "application/pdf";
        }
        return "application/octet-stream";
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
    public int update(Uri uri, ContentValues values, String selection,
            String[] selectionArgs) {
        throw new UnsupportedOperationException("Read-only provider");
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (!"r".equals(mode)) {
            throw new SecurityException("Only read access is supported");
        }
        final File file = resolve(uri);
        if (!file.exists() || !file.isFile()) {
            throw new FileNotFoundException(uri.toString());
        }
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    private File resolve(Uri uri) {
        final Context context = getContext();
        if (context == null) {
            throw new IllegalStateException("Provider has no context");
        }
        final java.util.List<String> segments = uri.getPathSegments();
        if (segments == null || segments.size() != 2
                || !CircExportHelper.SHARE_DIR.equals(segments.get(0))) {
            throw new IllegalArgumentException("Unknown share uri: " + uri);
        }
        final String name = segments.get(1);
        if (name.isEmpty() || ".".equals(name) || "..".equals(name)
                || name.indexOf('/') >= 0 || name.indexOf('\\') >= 0) {
            throw new IllegalArgumentException("Invalid share file name");
        }
        final File directory;
        final File file;
        try {
            directory = shareDirectory(context).getCanonicalFile();
            file = new File(directory, name).getCanonicalFile();
        } catch (IOException error) {
            throw new IllegalArgumentException("Cannot resolve share file", error);
        }
        if (!directory.equals(file.getParentFile())) {
            throw new IllegalArgumentException("Share file escapes cache directory");
        }
        return file;
    }
}
