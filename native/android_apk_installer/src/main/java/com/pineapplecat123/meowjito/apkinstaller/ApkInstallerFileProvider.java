package com.pineapplecat123.meowjito.apkinstaller;

import androidx.core.content.FileProvider;

/** Dedicated FileProvider subclass to avoid manifest merger collision with Godot's FileProvider. */
public class ApkInstallerFileProvider extends FileProvider {}
