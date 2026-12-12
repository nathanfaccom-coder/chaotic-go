const features=[
 'CAPTURE','1X1','1X1_VIPER','1X1_VIPER_TURN','1X1_BOMB_205',
 '104','105','106','106_TURN','107','110','ATTACK_LOCK','FALLEN_ALLIES','BORROWED_105','3X3_BOMB_205'
];

export async function activateDuardinClient(client,timeoutMs=3000){
 let timeout;
 let enabled=false;
 try{
  const response=await Promise.race([
   new Promise(resolve=>{timeout=setTimeout(resolve,timeoutMs);}),
   client.rpc('chaotic_get_duardin_client_capabilities')
  ]);
  enabled=response?.error==null&&response?.data?.protocol===1;
 }catch{
  // A legacy or unreachable backend must never enable the extended RPCs.
 }finally{
  clearTimeout(timeout);
 }
 for(const feature of features)globalThis['CHAOTIC_DUARDIN_'+feature+'_STAGING']=enabled;
 return enabled;
}
