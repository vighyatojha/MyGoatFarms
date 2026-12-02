package com.mygoatfarms.app

import androidx.core.content.FileProvider

/**
 * Own FileProvider subclass so it can never clash with the providers other
 * plugins (printing, image_picker...) declare in the merged manifest.
 */
class WhatsAppFileProvider : FileProvider()