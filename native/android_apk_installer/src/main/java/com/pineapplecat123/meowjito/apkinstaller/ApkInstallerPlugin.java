package com.pineapplecat123.meowjito.apkinstaller;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import androidx.annotation.NonNull;
import androidx.core.content.FileProvider;
import java.io.File;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

/**
 * Godot Android v2 plugin exposing in-app APK installation via FileProvider + Intent.ACTION_VIEW.
 * Singleton name in GDScript: "ApkInstaller"
 */
public class ApkInstallerPlugin extends GodotPlugin {
    public ApkInstallerPlugin(Godot godot) {
        super(godot);
    }

    @NonNull
    @Override
    public String getPluginName() {
        return "ApkInstaller";
    }

    @UsedByGodot
    public long getAppVersionCode() {
        Activity activity = getActivity();
        if (activity == null) {
            return 0L;
        }
        try {
            PackageManager pm = activity.getPackageManager();
            PackageInfo info = pm.getPackageInfo(activity.getPackageName(), 0);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                return info.getLongVersionCode();
            }
            @SuppressWarnings("deprecation")
            long code = info.versionCode;
            return code;
        } catch (Exception ignored) {
            return 0L;
        }
    }

    @UsedByGodot
    public boolean canRequestPackageInstalls() {
        Activity activity = getActivity();
        if (activity == null) {
            return false;
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return true;
        }
        return activity.getPackageManager().canRequestPackageInstalls();
    }

    @UsedByGodot
    public void openUnknownSourcesSettings() {
        Activity activity = getActivity();
        if (activity == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return;
        }
        Intent intent = new Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + activity.getPackageName())
        );
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        activity.startActivity(intent);
    }

    @UsedByGodot
    public boolean installApk(String absPath) {
        Activity activity = getActivity();
        if (activity == null || absPath == null || absPath.isEmpty()) {
            return false;
        }
        File apkFile = new File(absPath);
        if (!apkFile.exists() || !apkFile.isFile()) {
            return false;
        }
        try {
            String authority = activity.getPackageName() + ".apk_installer.fileprovider";
            Uri contentUri = FileProvider.getUriForFile(activity, authority, apkFile);
            Intent intent = new Intent(Intent.ACTION_VIEW);
            intent.setDataAndType(contentUri, "application/vnd.android.package-archive");
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            activity.startActivity(intent);
            return true;
        } catch (Exception ignored) {
            return false;
        }
    }
}
