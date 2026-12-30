{ lib }:
site:
let
  inherit (site) appliances router;
  inherit (site.lan) vlans hosts cables;

  body = 11;
  line = 18;

  # The faces the picture asks for set characters about 0.6em apart, which is how wide each text is taken to be.
  width = size: text: (lib.stringLength text * size * 3 + 4) / 5;
  maxOf = lib.foldl' lib.max 0;
  rankOf = list: lib.listToAttrs (lib.imap0 (i: name: lib.nameValuePair name i) list);

  # Where each length in a row starts, space apart, then where one more would; a length of 0 takes no room.
  starts =
    space: lengths:
    lib.foldl' (at: length: at ++ [ (lib.last at + (if length == 0 then 0 else length + space)) ]) [
      0
    ] lengths;
  span = space: lengths: lib.max 0 (lib.last (starts space lengths) - space);

  element =
    name: attributes: content:
    "<${name}${
      lib.concatStrings (lib.mapAttrsToList (key: value: " ${key}=\"${toString value}\"") attributes)
    }${if content == null then "/>" else ">${content}</${name}>"}\n";

  rect =
    class: x: y: w: h:
    element "rect" {
      inherit x y class;
      width = w;
      height = h;
    } null;

  ordered = lib.sort (
    a: b:
    let
      x = vlans.${a}.id;
      y = vlans.${b}.id;
    in
    if x != null && y != null then
      x < y
    else if x != null || y != null then
      x != null
    else
      a < b
  ) (lib.attrNames vlans);
  vlanRank = rankOf ordered;
  colour = vlan: toString (lib.mod vlanRank.${vlan} 8);

  # A cell is a text, a VLAN's square and tag (filled where it is untagged, outlined where tagged), or a run of cells.
  plain = text: { inherit text; };
  muted = text: {
    inherit text;
    class = "m";
  };
  heading = text: {
    inherit text;
    size = 13;
    class = "b";
  };
  vlanCell = untagged: vlan: {
    inherit vlan untagged;
    text = if vlans.${vlan}.id != null then toString vlans.${vlan}.id else vlan;
  };
  carried = carries: {
    cells =
      lib.optional (carries.untagged != null) (vlanCell true carries.untagged)
      ++ map (vlanCell false) (lib.sort (a: b: vlanRank.${a} < vlanRank.${b}) carries.tagged);
  };

  cellWidth =
    cell:
    if cell ? vlan then
      12 + width body cell.text
    else if cell ? cells then
      span 10 (map cellWidth cell.cells)
    else
      width (cell.size or body) cell.text;

  draw =
    x: y: cell:
    if cell ? vlan then
      rect "${if cell.untagged then "f" else "s"}${colour cell.vlan}" x (y - 8) 8 8
      + draw (x + 12) y (plain cell.text)
    else if cell ? cells then
      run 10 x y cell.cells
    else if cell.text == "" then
      ""
    else
      element "text" (
        {
          inherit x y;
          font-size = cell.size or body;
        }
        // lib.optionalAttrs (cell ? class) { inherit (cell) class; }
      ) (lib.escapeXML cell.text);

  run =
    space: x: y: cells:
    lib.concatStrings (
      lib.zipListsWith (start: draw (x + start) y) (starts space (map cellWidth cells)) cells
    );

  # A block knows its size before it is placed; svg draws it with its top left corner at x, y.
  block = width: height: svg: { inherit width height svg; };

  beside =
    space: blocks:
    block (span space (map (block: block.width) blocks)) (maxOf (map (block: block.height) blocks)) (
      x: y:
      lib.concatStrings (
        lib.zipListsWith (start: block: block.svg (x + start) y) (starts space (
          map (block: block.width) blocks
        )) blocks
      )
    );

  above =
    space: blocks:
    block (maxOf (map (block: block.width) blocks)) (span space (map (block: block.height) blocks)) (
      x: y:
      lib.concatStrings (
        lib.zipListsWith (start: block: block.svg x (y + start)) (starts space (
          map (block: block.height) blocks
        )) blocks
      )
    );

  # Blocks left to right, starting a new line where the next would pass the limit.
  flow =
    limit: across: down: blocks:
    above down (
      map (beside across) (
        lib.foldl' (
          lines: block:
          if lines != [ ] && (beside across (lib.last lines ++ [ block ])).width <= limit then
            lib.init lines ++ [ (lib.last lines ++ [ block ]) ]
          else
            lines ++ [ [ block ] ]
        ) [ ] blocks
      )
    );

  cells =
    size: list: block (span 14 (map cellWidth list)) (size + 6) (x: y: run 14 x (y + size) list);

  columnWidths =
    rows:
    map (i: maxOf (map (row: cellWidth (lib.elemAt row i)) rows)) (
      lib.range 0 (maxOf (map lib.length rows) - 1)
    );

  # Rows whose columns are as wide as the widths say, so that tables side by side can share them.
  tableOf =
    widths: rows:
    block (span 16 widths) (lib.length rows * line) (
      x: y:
      lib.concatStrings (
        lib.imap0 (
          i: row:
          lib.concatStrings (
            lib.zipListsWith (start: draw (x + start) (y + 12 + i * line)) (starts 16 widths) row
          )
        ) rows
      )
    );
  table = rows: tableOf (columnWidths rows) rows;

  section =
    title: blocks:
    above 12 [
      (cells 13 title)
      (beside 32 blocks)
    ];

  isDevice = name: appliances ? ${name} || name == router.machine;
  portsOf =
    name:
    if appliances ? ${name} then
      site.models.${appliances.${name}.model}.ports
    else
      lib.naturalSort (lib.attrNames router.ports);

  # Where the cable on a device's port leads, as { name, port }; null when no cable does.
  farEnd =
    name: port:
    let
      written = lib.findFirst (cable: cable.appliance == name && cable.port == port) null cables;
      incoming = lib.findFirst (cable: cable.to == name && cable.toPort == port) null cables;
    in
    if written != null then
      {
        name = written.to;
        port = written.toPort;
      }
    else if incoming != null then
      {
        name = incoming.appliance;
        inherit (incoming) port;
      }
    else
      null;
  end = far: if far.port == null then far.name else "${far.name} ${far.port}";

  uplinks = lib.mapAttrsToList (name: uplink: uplink // { inherit name; }) router.uplinks;

  # The router first, then each device after the one its first cable comes from.
  order =
    let
      visit =
        seen: name:
        if lib.elem name seen then
          seen
        else
          lib.foldl' visit (seen ++ [ name ]) (
            lib.concatMap (
              port:
              let
                far = farEnd name port;
              in
              lib.optional (far != null && isDevice far.name) far.name
            ) (portsOf name)
          );
    in
    lib.foldl' visit [ ] ([ router.name ] ++ lib.attrNames appliances);
  deviceRank = rankOf order;

  # A device's port: a row saying where it leads, the way up to a device drawn before it, or null for neither.
  portOf =
    name: port:
    let
      far = farEnd name port;
      uplink = lib.findFirst (uplink: name == router.name && uplink.port == port) null uplinks;
      label = if appliances ? ${name} then appliances.${name}.ports.${port}.label else null;
      carries =
        if appliances ? ${name} then
          appliances.${name}.ports.${port}.carries
        else
          router.ports.${port}.carries;
      carriesVlan = vlan: carries.untagged == vlan || lib.elem vlan carries.tagged;
      row = leads: address: {
        inherit carries;
        cells = [
          (
            if appliances ? ${name} then
              plain port
            else
              {
                cells = [
                  (plain port)
                  (muted router.ports.${port}.interface)
                ];
              }
          )
          leads
          address
          (carried carries)
        ];
      };
      priority = lib.optionalString (lib.length uplinks > 1) ", priority ${toString uplink.priority}";
    in
    if uplink != null then
      row (plain "uplink ${uplink.name}${priority}") (plain "")
    else if far != null && isDevice far.name && deviceRank.${far.name} < deviceRank.${name} then
      {
        inherit carries;
        up = "${port} to ${end far}";
      }
    else if far != null && isDevice far.name then
      row (plain (end far)) (plain "")
    else if far != null then
      row (plain (end far)) (
        if !hosts ? ${far.name} then
          muted "dhcp"
        else if carriesVlan hosts.${far.name}.vlan then
          plain hosts.${far.name}.ip
        else
          plain ""
      )
    else if label != null then
      row (muted label) (plain "")
    else if !appliances ? ${name} && (carried carries).cells != [ ] then
      row (plain "") (plain "")
    else
      null;

  devices = map (
    name:
    let
      ports = lib.filter (port: port.value != null) (
        map (port: lib.nameValuePair port (portOf name port)) (portsOf name)
      );
      up = lib.filter (port: port.value ? up) ports;
      appliance = appliances.${name};
    in
    {
      rows = lib.reverseList (lib.filter (port: port.value ? cells) ports);
      shown = lib.listToAttrs ports;
      header = above 4 (
        [
          (cells 13 (
            [ (heading name) ]
            ++ map muted (
              lib.optional (name == router.name) "router"
              ++ lib.optionals (appliances ? ${name}) (
                lib.optional (appliance.wifi != null) "access point"
                ++ [
                  appliance.model
                  appliance.lan.ip
                ]
                ++ lib.optional (appliance.location != null) appliance.location
              )
            )
          ))
        ]
        ++ lib.optional (up != [ ]) (cells body (map (port: muted port.value.up) up))
      );
      # A port shows its number, or its name when it has none; a gap sets each kind of port apart.
      slots =
        (lib.foldl'
          (
            drawn: port:
            let
              parts = builtins.match "(.*[^0-9]|)([0-9]*)" port;
              kind = lib.head parts;
              label = if lib.last parts == "" then port else lib.last parts;
              x = drawn.x + (if drawn.kind != null && drawn.kind != kind then 8 else 0);
              w = lib.max 15 (width 9 label + 4);
            in
            {
              x = x + w + 2;
              inherit kind;
              list = drawn.list ++ [
                {
                  inherit
                    port
                    label
                    x
                    w
                    ;
                }
              ];
            }
          )
          {
            x = 6;
            kind = null;
            list = [ ];
          }
          (portsOf name)
        ).list;
    }
  ) order;

  faceplate = device: (lib.last device.slots).x + (lib.last device.slots).w + 6;
  rows = lib.concatMap (device: map (row: row.value.cells) device.rows) devices;
  rowsLeft = maxOf (map faceplate devices) + 32;
  rowStarts = map (start: rowsLeft + start) (starts 16 (columnWidths rows));
  rowsWidth = rowsLeft + span 16 (columnWidths rows);

  drawDevice =
    device:
    block (lib.max device.header.width (if device.rows == [ ] then faceplate device else rowsWidth))
      (device.header.height + 34 + (if device.rows == [ ] then 0 else 10 + lib.length device.rows * line))
      (
        x: y:
        let
          top = y + device.header.height + 6;
          bottom = top + 28;
          slotOf = port: lib.findFirst (slot: slot.port == port) null device.slots;
          rowY = i: bottom + 16 + i * line;
        in
        device.header.svg x y
        + rect "box" x top (faceplate device) 28
        + lib.concatMapStrings (
          slot:
          let
            shown = device.shown.${slot.port} or null;
          in
          rect (if shown == null then "idle" else "port") (x + slot.x) (top + 5) slot.w 16
          + element "text" (
            {
              x = x + slot.x + slot.w / 2;
              y = top + 17;
              font-size = 9;
              text-anchor = "middle";
            }
            // lib.optionalAttrs (shown == null) { class = "m"; }
          ) slot.label
          + lib.optionalString (shown != null && shown.carries.untagged != null) (
            rect "f${colour shown.carries.untagged}" (x + slot.x) (top + 22) slot.w 2
          )
        ) device.slots
        + lib.concatStrings (
          lib.imap0 (
            i: row:
            let
              middle = x + (slotOf row.name).x + (slotOf row.name).w / 2;
            in
            element "polyline" {
              class = "wire";
              points = "${toString middle},${toString bottom} ${toString middle},${toString (rowY i - 4)} ${toString (x + rowsLeft - 8)},${toString (rowY i - 4)}";
            } null
            + lib.concatStrings (lib.zipListsWith (start: draw (x + start) (rowY i)) rowStarts row.value.cells)
          ) device.rows
        )
      );

  # "nas tcp 80 443 udp 53", or nothing when the set names no port.
  portsOn =
    what: allowed:
    let
      named =
        protocol:
        lib.optional (allowed.${protocol} != [ ])
          "${protocol} ${lib.concatMapStringsSep " " toString allowed.${protocol}}";
      ports = named "tcp" ++ named "udp";
    in
    lib.optional (ports != [ ]) "${what} ${lib.concatStringsSep " " ports}";

  reach =
    vlan:
    let
      allBut = vlan.reaches.everythingBut;
      reached =
        lib.optional (allBut != null)
          "everything${lib.optionalString (allBut != [ ]) " but ${lib.concatStringsSep ", " allBut}"}"
        ++ lib.optional (allBut == null && vlan.reaches.wan) "the internet"
        ++ lib.concatLists (lib.mapAttrsToList portsOn vlan.reaches.hosts)
        ++ portsOn "the router" vlan.reaches.router;
    in
    if reached != [ ] then lib.concatStringsSep ", " reached else "only the router";

  fromInternet = lib.concatStringsSep ", " (
    portsOn "the router" site.router.open
    ++ lib.concatLists (lib.mapAttrsToList (_: passed: portsOn passed.host passed) site.router.forwards)
  );

  vlanTable = table (
    map (name: [
      (vlanCell true name)
      (plain (if vlans.${name}.id != null then name else ""))
      (plain vlans.${name}.cidr)
      (plain (reach vlans.${name}))
    ]) ordered
    ++ lib.optional (fromInternet != "") [
      (plain "")
      (plain "")
      (muted "the internet")
      (plain fromInternet)
    ]
  );

  wifiTable = table (
    map
      (
        name:
        let
          wifi = site.wifi.${name};
          broadcasting = lib.filter (
            device: appliances ? ${device} && lib.elem name (lib.toList appliances.${device}.wifi)
          ) order;
        in
        [
          (plain wifi.ssid)
          (vlanCell true wifi.vlan)
          (muted wifi.security)
          (muted (if wifi.hidden then "hidden" else ""))
          (plain "on ${lib.concatStringsSep ", " broadcasting}")
        ]
      )
      (
        lib.sort (a: b: vlanRank.${site.wifi.${a}.vlan} < vlanRank.${site.wifi.${b}.vlan}) (
          lib.attrNames site.wifi
        )
      )
  );
  blocked = lib.length site.wifiBlocked;

  cabled = map (cable: cable.to) cables;
  others =
    map
      (
        name:
        let
          machine = site.machines.${name};
        in
        if hosts ? ${name} then
          [
            (plain name)
            (plain hosts.${name}.ip)
            (vlanCell true hosts.${name}.vlan)
            (muted (if site.vms ? ${name} then "vm on ${site.vms.${name}.host}" else ""))
          ]
        else if machine.tailnet != null then
          [
            (plain name)
            (plain machine.tailnet)
            (muted "tailnet")
            (plain "")
          ]
        else
          [
            (plain name)
            (muted "no address")
            (plain "")
            (plain "")
          ]
      )
      (
        lib.filter (name: !lib.elem name cabled && !isDevice name) (lib.attrNames (hosts // site.machines))
      );

  limit = maxOf ([ rowsWidth ] ++ map (device: device.header.width) devices);
  othersColumns = lib.max 1 (
    lib.min ((limit + 32) / ((table others).width + 32)) ((lib.length others + 3) / 4)
  );
  perColumn = (lib.length others + othersColumns - 1) / othersColumns;

  picture = above 32 [
    (flow limit 48 28 (map drawDevice devices))
    (flow limit 48 28 (
      [
        (section
          [
            (heading "VLANs")
            (muted "a filled square is untagged, an outlined one tagged")
          ]
          [ vlanTable ]
        )
      ]
      ++ lib.optional (site.wifi != { }) (
        section (
          [ (heading "Wi-Fi") ]
          ++ lib.optional (blocked > 0) (
            muted "${toString blocked} MAC address${lib.optionalString (blocked > 1) "es"} kept off"
          )
        ) [ wifiTable ]
      )
      ++ lib.optional (others != [ ]) (
        section [ (heading "Hosts without a cable") ] (
          map (i: tableOf (columnWidths others) (lib.sublist (i * perColumn) perColumn others)) (
            lib.range 0 (othersColumns - 1)
          )
        )
      )
    ))
  ];

  canvasWidth = toString (picture.width + 48);
  canvasHeight = toString (picture.height + 48);
in
''
  <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${canvasWidth} ${canvasHeight}" width="${canvasWidth}" height="${canvasHeight}">
  <style>
  text{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,"DejaVu Sans Mono",monospace;fill:#1f2328}
  .b{font-weight:600}
  .m{fill:#656d76}
  rect,polyline{shape-rendering:crispEdges;fill:none;stroke-width:1}
  .box{stroke:#656d76}
  .port{stroke:#1f2328}
  .idle{stroke:#d0d7de}
  .wire{stroke:#8c959f}
  .f0{fill:#5182c1}.f1{fill:#b06f35}.f2{fill:#539156}.f3{fill:#9d6aa9}.f4{fill:#009494}.f5{fill:#b9645e}.f6{fill:#908126}.f7{fill:#7a76bf}
  .s0{stroke:#5182c1}.s1{stroke:#b06f35}.s2{stroke:#539156}.s3{stroke:#9d6aa9}.s4{stroke:#009494}.s5{stroke:#b9645e}.s6{stroke:#908126}.s7{stroke:#7a76bf}
  @media (prefers-color-scheme:dark){
  text{fill:#e6edf3}
  .m{fill:#9198a1}
  .box{stroke:#9198a1}
  .port{stroke:#e6edf3}
  .idle{stroke:#30363d}
  .wire{stroke:#656d76}
  .f0{fill:#74a7e8}.f1{fill:#d7935a}.f2{fill:#77b779}.f3{fill:#c38ecf}.f4{fill:#36baba}.f5{fill:#e18881}.f6{fill:#b5a64f}.f7{fill:#9d9be7}
  .s0{stroke:#74a7e8}.s1{stroke:#d7935a}.s2{stroke:#77b779}.s3{stroke:#c38ecf}.s4{stroke:#36baba}.s5{stroke:#e18881}.s6{stroke:#b5a64f}.s7{stroke:#9d9be7}
  }
  </style>
  ${picture.svg 24 24}</svg>
''
