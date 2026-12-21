{ lib }:
let
  octets = address: map lib.toIntBase10 (lib.splitString "." address);

  isAddress =
    address:
    builtins.isString address
    && builtins.match "([0-9]{1,3}\\.){3}[0-9]{1,3}" address != null
    && lib.all (octet: octet <= 255) (octets address);

  toNumber = address: lib.foldl' (number: octet: number * 256 + octet) 0 (octets address);

  fromNumber =
    number:
    lib.concatMapStringsSep "." (shift: toString (lib.mod (number / shift) 256)) [
      16777216
      65536
      256
      1
    ];

  powerOfTwo = n: if n == 0 then 1 else 2 * powerOfTwo (n - 1);

  parseBlock =
    block:
    let
      parts = builtins.match "([0-9.]+)/([0-9]{1,2})" block;
      size = powerOfTwo (32 - lib.toIntBase10 (lib.elemAt parts 1));
      first = toNumber (lib.elemAt parts 0);
    in
    {
      inherit size first;
      last = first + size - 1;
    };

  isBlock =
    block:
    let
      parts = if builtins.isString block then builtins.match "([0-9.]+)/([0-9]{1,2})" block else null;
    in
    parts != null
    && isAddress (lib.elemAt parts 0)
    && lib.toIntBase10 (lib.elemAt parts 1) <= 32
    && lib.mod (parseBlock block).first (parseBlock block).size == 0;
in
{
  inherit
    isAddress
    isBlock
    toNumber
    ;

  inBlock =
    block: address:
    let
      number = toNumber address;
    in
    number >= (parseBlock block).first && number <= (parseBlock block).last;

  overlap =
    a: b: (parseBlock a).first <= (parseBlock b).last && (parseBlock b).first <= (parseBlock a).last;

  host = block: n: fromNumber ((parseBlock block).first + n);

  # A text DHCP client id as it goes on the wire: type 0, then the text's bytes.
  textClientId =
    text:
    lib.concatMapStringsSep ":" (
      byte: lib.fixedWidthString 2 "0" (lib.toLower (lib.toHexString byte))
    ) ([ 0 ] ++ map lib.strings.charToInt (lib.stringToCharacters text));

  parseCableEnd =
    end:
    let
      parts = if builtins.isString end then builtins.match "([^:/ ]+)(:([^:/ ]+))?" end else null;
    in
    if parts == null then
      null
    else
      {
        name = lib.elemAt parts 0;
        port = lib.elemAt parts 2;
      };

  carried = untagged: tagged: {
    inherit untagged;
    tagged = lib.sort lib.lessThan (lib.unique (lib.remove untagged tagged));
  };
}
