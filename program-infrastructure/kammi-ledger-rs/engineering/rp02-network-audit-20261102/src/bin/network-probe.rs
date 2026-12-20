//! Synthetic loopback-only network probe. Startup failure is never denial.
use std::{io::Write, net::{TcpStream,UdpSocket,SocketAddr},time::Duration,path::Path};
use windows_sys::Win32::{Networking::WinSock::{WSAStartup,WSACleanup,WSADATA},
    System::Registry::{RegOpenKeyExW,RegCloseKey,HKEY_LOCAL_MACHINE,KEY_READ,KEY_WOW64_64KEY}};
use rp02_projection_synthetic::windows::SYNTHETIC_ROOT;

fn registry_status() -> Vec<u32> {
    [r"SYSTEM\CurrentControlSet\Services\WinSock2\Parameters",
     r"SYSTEM\CurrentControlSet\Services\WinSock2\Parameters\Protocol_Catalog9",
     r"SYSTEM\CurrentControlSet\Services\WinSock2\Parameters\NameSpace_Catalog5"]
        .into_iter().map(|key| {
            let key:Vec<u16>=key.encode_utf16().chain(Some(0)).collect();
            let mut handle=std::ptr::null_mut();
            let status=unsafe{RegOpenKeyExW(HKEY_LOCAL_MACHINE,key.as_ptr(),0,
                KEY_READ|KEY_WOW64_64KEY,&mut handle)};
            if status==0 {unsafe{RegCloseKey(handle);}}
            status
        }).collect()
}
fn classify(result:std::io::Result<()>) -> serde_json::Value {
    match result {
        Ok(())=>serde_json::json!({"verdict":"CONNECTION_ALLOWED","error":null}),
        Err(error) if error.raw_os_error()==Some(10013)=>
            serde_json::json!({"verdict":"DENIED_BY_POLICY","error":10013}),
        Err(error)=>serde_json::json!({"verdict":"PROBE_UNAVAILABLE","error":error.raw_os_error()}),
    }
}
fn main() -> Result<(),Box<dyn std::error::Error>> {
    let args:Vec<_>=std::env::args().skip(1).collect();
    if args.len()!=5 || !matches!(args[0].as_str(),"positive"|"restricted") {return Err("argument scope".into());}
    let restricted=args[0]=="restricted";
    // The broker independently validates the actual LPAC process token before
    // resuming the restricted role; no capabilities are added for this probe.
    let ports:Vec<u16>=args[1..].iter().map(|s|s.parse()).collect::<Result<_,_>>()?;
    if ports.contains(&0){return Err("zero port".into());}
    let registry=registry_status();
    let mut data:WSADATA=unsafe{std::mem::zeroed()};
    let startup=unsafe{WSAStartup(0x0202,&mut data)};
    let mut results=Vec::with_capacity(4);
    for (index,port) in ports.iter().enumerate(){
        if startup!=0 {
            results.push(serde_json::json!({"verdict":"PROBE_UNAVAILABLE","error":startup}));
            continue;
        }
        let address:SocketAddr=if index%2==0 {format!("127.0.0.1:{port}")}else{format!("[::1]:{port}")}.parse()?;
        let result=if index<2 {
            TcpStream::connect_timeout(&address,Duration::from_secs(1)).map(drop)
        }else{
            UdpSocket::bind(if index%2==0{"127.0.0.1:0"}else{"[::1]:0"})
                .and_then(|s|s.send_to(&[0],address)).map(|_|())
        };
        results.push(classify(result));
    }
    if startup==0 {unsafe{WSACleanup();}}
    let value=serde_json::json!({"schema":"RP02_SYNTHETIC_NETWORK_DIAGNOSTIC_V1",
        "process_id":std::process::id(),"restricted":restricted,
        "winsock_startup":startup,"registry_open_statuses":registry,
        "protocol_order":["TCP4","TCP6","UDP4","UDP6"],"results":results,
        "historical_access":false});
    let raw=kammi_jcs::canonical(&value)?;
    if restricted {
        let mut out=std::fs::OpenOptions::new().create_new(true).write(true)
            .open(Path::new(SYNTHETIC_ROOT).join("reports/network.json"))?;
        out.write_all(&raw)?;out.sync_all()?;
    } else {std::io::stdout().write_all(&raw)?;}
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_explicit_access_denial_qualifies() {
        assert_eq!(classify(Err(std::io::Error::from_raw_os_error(10013)))["verdict"],"DENIED_BY_POLICY");
        for code in [10107,10061,10060,10093,5] {
            assert_eq!(classify(Err(std::io::Error::from_raw_os_error(code)))["verdict"],"PROBE_UNAVAILABLE");
        }
    }
    #[test]
    fn success_is_reported_as_allowed() {
        assert_eq!(classify(Ok(()))["verdict"],"CONNECTION_ALLOWED");
    }
}
