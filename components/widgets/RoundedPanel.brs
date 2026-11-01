sub init()
    layout()
end sub
sub layout()
    w=m.top.panelWidth:h=m.top.panelHeight:r=m.top.radius
    x=m.top.findNode("x"):y=m.top.findNode("y")
    if x=invalid or y=invalid then return
    x.translation=[r,0]:x.width=w-2*r:x.height=h:x.color=m.top.fillColor
    y.translation=[0,r]:y.width=w:y.height=h-2*r:y.color=m.top.fillColor
    positions={tl:[0,0],tr:[w-r,0],bl:[0,h-r],br:[w-r,h-r]}
    for each id in positions
        corner=m.top.findNode(id)
        corner.translation=positions[id]:corner.width=r:corner.height=r:corner.blendColor=m.top.fillColor
    end for
end sub
