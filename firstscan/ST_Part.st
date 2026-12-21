// One part on the belt, as the tracker remembers it.
TYPE ST_Part :
STRUCT
    bValid     : BOOL;     // slot in use
    nId        : UDINT;    // part ID, given at the trigger
    bReject    : BOOL;     // tall box = reject
    lrLatchPos : LREAL;    // encoder position at the trigger [m]
    lrElapsed  : LREAL;    // time since the trigger [s], used only in time mode
    bDiverted  : BOOL;     // diverter already fired for this part
END_STRUCT
END_TYPE
