package dev.tailpower.tailpower_app

import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

abstract class BasePowerTileService(private val action: String, private val label: String) :
    TileService() {
    override fun onStartListening() {
        super.onStartListening()
        qsTile?.apply {
            this.label = this@BasePowerTileService.label
            state = Tile.STATE_INACTIVE
            updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        PowerActionExecutor.execute(this, action)
        qsTile?.apply {
            state = Tile.STATE_ACTIVE
            updateTile()
            postReset()
        }
    }

    private fun postReset() {
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            qsTile?.apply {
                state = Tile.STATE_INACTIVE
                updateTile()
            }
        }, 700)
    }
}

class LockTileService : BasePowerTileService("lock", "PC Lock")
class SleepTileService : BasePowerTileService("sleep", "PC Sleep")
class PowerOffTileService : BasePowerTileService("shutdown", "PC Off")
