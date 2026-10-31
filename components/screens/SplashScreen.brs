' =============================================================================
' SplashScreen.brs — Controlador da abertura animada JessFlix
' =============================================================================
sub init()
    m.subtitleLabel = m.top.findNode("subtitleLabel")
    m.introAnim = m.top.findNode("introAnim")
    m.finishTimer = m.top.findNode("finishTimer")
    m.finishTimer.observeField("fire", "onSplashTimerFired")

    m.introAnim.control = "start"
    m.finishTimer.control = "start"
end sub

sub onStatusTextChanged()
    if m.subtitleLabel <> invalid and m.top.statusText <> "" then
        m.subtitleLabel.text = m.top.statusText
    end if
end sub

sub onSplashTimerFired()
    print "[JESSFLIX_LOG][TIMER_EVENT] owner=SplashScreen callback=onSplashTimerFired"
    m.top.splashCompleted = true
end sub
