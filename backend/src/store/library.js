const bucket = 'lingualink-learn';

// Only the API service account reads these objects. Never use public avatar URLs.
export function libraryStore(supabase) {
  const storage = supabase.storage;
  const files = storage.from(bucket);
  async function available(create) {
    let {data,error} = await storage.getBucket(bucket);
    if (error && Number(error.statusCode) === 404) {
      if (!create) return false;
      const result = await storage.createBucket(bucket, {
        public:false, fileSizeLimit:2097152, allowedMimeTypes:['application/json'],
      });
      if (result.error && Number(result.error.statusCode) !== 409) throw result.error;
      ({data,error} = await storage.getBucket(bucket));
    }
    if (error) throw error;
    if (data.public !== false) throw new Error('Learn requires a private bucket.');
    return true;
  }

  return {
    async readLibrary(id) {
      const empty = {words:[],done:[],notes:{}};
      if (!await available(false)) return empty;
      const listed = await files.list(id,{limit:1,search:'library.json'});
      if (listed.error) throw listed.error;
      if (!listed.data.some(item=>item.name==='library.json')) return empty;
      const {data,error} = await files.download(id+'/library.json');
      if (error) throw error;
      return JSON.parse(await data.text());
    },
    async writeLibrary(id, book) {
      await available(true);
      const {error} = await files.upload(id+'/library.json',Buffer.from(JSON.stringify(book)),{
        contentType:'application/json', cacheControl:'0', upsert:true,
      });
      if (error) throw error;
    },
  };
}
