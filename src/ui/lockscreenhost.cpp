#include "ui/lockscreenhost.h"

// macOS implementation lives in lockscreenhost_mac.mm.
#if !defined(Q_OS_MACOS)

LockScreenHost::LockScreenHost(QObject *parent) : QObject(parent) {}
LockScreenHost::~LockScreenHost() = default;
bool LockScreenHost::supported() const { return false; }
void LockScreenHost::attach(QWindow *, qreal) {}
void LockScreenHost::attachStage(QWindow *) {}
QSizeF LockScreenHost::screenSize() const { return {}; }
void LockScreenHost::setShown(QWindow *, bool) {}
void LockScreenHost::reposition(QWindow *) {}
void LockScreenHost::detach(QWindow *) {}
void LockScreenHost::setLocked(bool locked)
{
    if (m_locked == locked)
        return;
    m_locked = locked;
    emit lockedChanged();
}

#endif
